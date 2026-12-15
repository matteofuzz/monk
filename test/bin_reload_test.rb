require_relative "test_helper"
require "open3"
require "tmpdir"

# Monk::Bin.reload, bin/server's loop in development, run as bin/server
# runs it: its own process, a command it starts again on a change.
class BinReloadTest < Minitest::Test
  # Records each start, then waits to be stopped.
  CHILD = <<~RUBY.freeze
    File.write(ARGV[0], "start\\n", mode: "a")
    trap("TERM") { exit }
    sleep
  RUBY

  # Records its start and ends at once, as a server whose app fails to boot.
  CRASHING_CHILD = <<~RUBY.freeze
    File.write(ARGV[0], "start\\n", mode: "a")
    exit 1
  RUBY

  def test_a_changed_file_restarts_the_command
    with_reload(CHILD) do |dir, starts|
      wait_for { starts.call == 1 }
      touch(dir, "app/routes/x.rb")
      wait_for { starts.call == 2 }
    end
  end

  def test_a_change_to_env_restarts_it_and_one_outside_the_watched_paths_doesnt
    with_reload(CHILD) do |dir, starts|
      wait_for { starts.call == 1 }
      touch(dir, "public/app.css")
      sleep 0.5
      assert_equal 1, starts.call

      touch(dir, ".env")
      wait_for { starts.call == 2 }
    end
  end

  def test_a_command_that_ends_on_its_own_starts_again_at_the_next_change
    with_reload(CRASHING_CHILD) do |dir, starts, out|
      wait_for { out.call.include?("waiting for a change") }
      assert_equal 1, starts.call

      touch(dir, "config/load.rb")
      wait_for { starts.call == 2 }
    end
  end

  def test_term_stops_the_command_and_exits_zero
    with_reload(CHILD) do |_dir, starts, _out, pid|
      wait_for { starts.call == 1 }
      Process.kill("TERM", pid)
      _, status = Process.wait2(pid)

      assert_equal 0, status.exitstatus
    end
  end

  private

  def with_reload(child)
    Dir.mktmpdir("monk-reload") do |dir|
      FileUtils.mkdir_p(File.join(dir, "app/routes"))
      FileUtils.mkdir_p(File.join(dir, "config"))
      FileUtils.mkdir_p(File.join(dir, "public"))
      File.write(File.join(dir, "child.rb"), child)
      log = File.join(dir, "starts.log")
      script = 'require "monk/bin"; exit Monk::Bin.reload(ARGV[0], [RbConfig.ruby, "child.rb", ARGV[1]], interval: 0.1)'
      out_r, out_w = IO.pipe
      pid = Process.spawn(RbConfig.ruby, "-W0", "-I", File.expand_path("../lib", __dir__), "-e", script, dir, log,
        out: out_w, err: out_w,)
      out_w.close
      output = +""
      reader = Thread.new { out_r.each_line { |line| output << line } }
      starts = -> { File.exist?(log) ? File.readlines(log).size : 0 }
      begin
        yield dir, starts, -> { output.dup }, pid
      ensure
        begin
          Process.kill("TERM", pid)
          Process.wait(pid)
        rescue Errno::ESRCH, Errno::ECHILD
          nil
        end
        reader.join(5)
      end
    end
  end

  # A new modification time, a second later than any the file had: some
  # file systems keep whole seconds.
  def touch(dir, path)
    full = File.join(dir, path)
    File.write(full, "# #{rand}\n")
    time = Time.now + 2
    File.utime(time, time, full)
  end

  def wait_for(timeout: 10)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + timeout
    until yield
      flunk "timed out" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
      sleep 0.05
    end
  end
end
