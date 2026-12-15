require "rbconfig"

module Monk
  # What a scaffolded app's bin/ scripts run their work in:
  #
  #   Monk::Bin.run(__FILE__) do
  #     require_relative "../config/persistence"
  #     ...
  #   end
  #
  # An unreachable Postgres or Redis, a missing database, refused
  # credentials or an unset setting end the script with what failed, which
  # setting decides it, and the commands that fix it (the same as SETUP.md),
  # on stderr, exit 1 -- not a backtrace. Anything else is re-raised as it
  # is. Errors are recognized by class name, so this file loads neither pg
  # nor redis (docs/adr/0017).
  module Bin
    # bin/websocket_server's GC settings: keep the heap 60-90% free. On Ruby
    # 4.0 a GC runs whenever new connection Ractors have used up the free
    # pages of the smallest heap (each takes one, however little it
    # allocates), and every GC stops and marks every open socket: at 15K
    # sockets held, these run 6-30x fewer GCs, for ~30% more memory. Measured
    # to change nothing on 4.1, whose Ractors have heaps of their own.
    WEBSOCKET_GC_ENV = {
      "RUBY_GC_HEAP_FREE_SLOTS_MIN_RATIO" => "0.6",
      "RUBY_GC_HEAP_FREE_SLOTS_GOAL_RATIO" => "0.8",
      "RUBY_GC_HEAP_FREE_SLOTS_MAX_RATIO" => "0.9",
    }.freeze

    # bin/check's first step, in the app's directory: load the app and boot
    # it, as config.ru does. An error ends it the way the bin/ scripts end.
    CHECK_BOOT = <<~RUBY.freeze
      require "bundler/setup"
      require "monk/bin"
      Monk::Bin.run("bin/check") do
        require File.expand_path("config/load")
        require File.expand_path("app/app")
        Monk.boot(App)
      end
    RUBY

    class << self
      # Ruby reads settings like these only when it boots, so a script
      # that needs them starts itself again, once, with the ones the
      # environment doesn't set; what it does set wins. Call it first,
      # before the script loads the app. The same PID throughout. Of the
      # flags given to ruby itself, only the warning level is carried over
      # (RUBYOPT is, whole).
      def boot_with_env!(script, env)
        missing = env.reject { |name, _| ENV.key?(name) }
        return if missing.empty?

        # exec drops what's still buffered.
        $stdout.flush
        $stderr.flush
        exec(missing, RbConfig.ruby, *warning_flags, script, *ARGV)
      end

      # Runs the script in `count` processes: this one starts that many
      # copies of it, then only waits on them, passing INT and TERM on; in
      # each copy (MONK_BIN_PROCESS set) it returns at once. Copies, not
      # forks: on macOS a forked child that opens a Postgres connection
      # crashes in the Objective-C runtime, and a fresh process inherits
      # nothing. If one ends on its own (a crash, a service down at boot),
      # the others are stopped too, and this process exits with its status,
      # so whatever restarts the script restarts them all. With 1, returns
      # at once, in this process.
      def spawn_processes!(script, count)
        unless count.is_a?(Integer) && count.positive?
          raise ArgumentError, "the process count must be a positive Integer, got #{count.inspect}"
        end
        return if count == 1 || ENV.key?("MONK_BIN_PROCESS")

        # Each in its own process group, so a Ctrl-C at the terminal
        # reaches it once, passed on from here, and not twice.
        pids = Array.new(count) do |index|
          env = { "MONK_BIN_PROCESS" => (index + 1).to_s }
          Process.spawn(env, RbConfig.ruby, *warning_flags, script, *ARGV, pgroup: true)
        end
        exit supervise(pids)
      end

      # bin/check: whether the app is done. It boots, its test database is
      # migrated (it's disposable) and the development one's pending
      # migrations are listed, its tests pass. Each step in its own
      # process, as a developer runs it, so a service that's down says so
      # as the bin/ scripts do; the first step that fails ends the check.
      # Returns the exit status: 0 only if every step passed.
      def check(root)
        steps = [["boot", [RbConfig.ruby, *warning_flags, "-e", CHECK_BOOT]]]
        if File.exist?(File.join(root, "bin/migrate"))
          steps << ["test database", [test_env(root), RbConfig.ruby, *warning_flags, "bin/migrate"]]
          steps << ["development database", [RbConfig.ruby, *warning_flags, "bin/migrate", "status"]]
        end
        steps << ["tests", %w[bundle exec rake test]]

        steps.each do |name, command|
          $stdout.puts "bin/check: #{name}"
          $stdout.flush
          _, status = Process.wait2(Process.spawn(*command, chdir: root))
          next if status.success?

          $stderr.puts "bin/check: failed at #{name}" # rubocop:disable Style/StderrPuts
          return status.exitstatus || 1
        end
        $stdout.puts "bin/check: done"
        0
      end

      # bin/server in development: runs `command` (kino) and starts it
      # again whenever a file under the watched directories, or one of the
      # watched files, changes, is added or removed. Polled, no gem: an
      # app's files are few. A command that ends on its own (a boot error)
      # is started again at the next change. INT or TERM stop it and
      # return 0.
      def reload(root, command, watch: %w[app config .env], interval: 0.5, out: $stdout)
        stopping = false
        pid = nil
        %w[INT TERM].each do |name|
          trap(name) do
            stopping = true
            terminate(pid) if pid
          end
        end

        until stopping
          seen = watched(root, watch)
          pid = Process.spawn(*command, chdir: root, pgroup: true)
          changed = false
          until stopping || changed
            sleep interval
            if pid && Process.wait(pid, Process::WNOHANG)
              pid = nil
              say(out, "bin/server: stopped; waiting for a change to start it again") unless stopping
            end
            changed = watched(root, watch) != seen
          end
          next unless pid

          stop(pid)
          pid = nil
          say(out, "bin/server: a file changed, restarting") unless stopping
        end
        stop(pid) if pid
        0
      end

      def run(script)
        yield
      rescue StandardError => e
        message = explain(e, script)
        raise unless message

        # Not warn: it prints nothing when $VERBOSE is nil (ruby -W0), and
        # this message is the whole point of the failure.
        $stderr.puts message # rubocop:disable Style/StderrPuts
        exit 1
      end

      # The explanation for an error, or nil when it's not one of the above.
      def explain(error, script)
        context = Context.for(script)

        case error.class.name
        when "PG::ConnectionBad" then postgres(error, context)
        when "Redis::CannotConnectError" then redis(context)
        when "Monk::WebSocket::ListenError" then fanout(error, context)
        when "Monk::MissingSettingError" then missing_setting(error.message[/ENV\["([^"]+)"\]/, 1], context)
        when "KeyError" then missing_setting(error.key, context) if error.receiver.equal?(ENV)
        end
      end

      private

      # .env.test's values, for a variable the environment doesn't set:
      # what test/test_helper.rb loads, so the test database is migrated.
      def test_env(root)
        path = File.join(root, ".env.test")
        return {} unless File.exist?(path)

        File.readlines(path, chomp: true).filter_map do |line|
          name, value = line.match(/\A\s*([A-Za-z_][A-Za-z0-9_]*)=(.*)\z/)&.captures
          [name, value.delete_prefix('"').delete_suffix('"')] if name && !ENV.key?(name)
        end.to_h.merge("MONK_ENV" => ENV.fetch("MONK_ENV", "test"))
      end

      # The warning level this Ruby runs at, as flags for another: a script
      # started with -W0 stays quiet when it starts again.
      def warning_flags
        flags = []
        flags << "-W0" if $VERBOSE.nil?
        flags << "-W:no-experimental" unless Warning[:experimental]
        flags
      end

      # Waits until every pid has ended, and returns the first nonzero
      # status among them, or 0.
      def supervise(pids)
        stop = -> { pids.each { |pid| terminate(pid) } }
        stopping = false
        %w[INT TERM].each do |name|
          trap(name) do
            stopping = true
            stop.call
          end
        end
        status = 0
        until pids.empty?
          pid, process_status = Process.wait2
          pids.delete(pid)
          status = process_status.exitstatus || 1 if status.zero? && !process_status.success?
          next if stopping

          stopping = true
          stop.call
        end
        status
      end

      # A line now, not when the buffer fills: stdout may be a pipe.
      def say(out, line)
        out.puts line
        out.flush
      end

      # Every watched file's modification time: a change, an added file or
      # a removed one changes the Hash.
      def watched(root, watch)
        watch.flat_map { |entry| [entry, *Dir.glob("#{entry}/**/*", base: root)] }
             .filter_map { |path| [path, File.mtime(File.join(root, path))] if File.file?(File.join(root, path)) }
             .to_h
      rescue Errno::ENOENT # removed while listing it: list again
        retry
      end

      # TERM, and KILL if it hasn't ended within `grace` seconds.
      def stop(pid, grace: 5)
        terminate(pid)
        (grace * 10).times do
          return if Process.wait(pid, Process::WNOHANG)

          sleep 0.1
        end
        Process.kill("KILL", pid)
        Process.wait(pid)
      end

      def terminate(pid)
        Process.kill("TERM", pid)
      rescue Errno::ESRCH
        nil # already gone
      end

      def postgres(error, context)
        host = error.message[/server at "([^"]+)"/, 1] || ENV.fetch("DB_HOST", "127.0.0.1")
        port = error.message[/port (\d+)/, 1] || ENV.fetch("DB_PORT", "5432")
        at = "Postgres at #{host}:#{port}"

        if (database = error.message[/database "([^"]+)" does not exist/, 1])
          context.message("database \"#{database}\" doesn't exist on #{at} (DB_NAME in .env).",
            "Create it (it asks for DB_PASSWORD), then run #{context.name} again -- SETUP.md:",
            "createdb -h #{host} -p #{port} -U #{ENV.fetch("DB_USER", "postgres")} #{database}",)
        elsif (user = error.message[/authentication failed for user "([^"]+)"/, 1])
          context.message("#{at} refused user \"#{user}\" (DB_USER/DB_PASSWORD in .env).",
            "Check them, then run #{context.name} again.",)
        elsif error.message.include?("Connection refused")
          context.message("can't connect to #{at} (DB_HOST/DB_PORT in .env).",
            "Start it, then run #{context.name} again -- SETUP.md:",
            "docker run --rm -d -p #{port}:5432 -e POSTGRES_PASSWORD=postgres --name #{context.app}_pg postgres:16",)
        else
          context.message("can't connect to #{at} (DB_* in .env): #{error.message.lines.first.strip}")
        end
      end

      # The WS process's subscriber connection, opened by listen! at boot.
      def fanout(error, context)
        if error.message.include?("RedisFanout")
          redis(context)
        elsif error.message.include?("PgFanout")
          postgres(error, context)
        end
      end

      def redis(context)
        url = ENV.fetch("REDIS_URL", "redis://localhost:6379/0")
        port = url[%r{//[^/]*:(\d+)}, 1] || "6379"
        shown = url.sub(%r{//([^@/]*):[^@/]*@}, '//\1:***@') # never the password
        context.message("can't connect to Redis at #{shown} (REDIS_URL in .env).",
          "Start it, then run #{context.name} again -- SETUP.md:",
          "docker run --rm -d -p #{port}:6379 --name #{context.app}_redis redis:7",)
      end

      def missing_setting(name, context)
        return unless name

        context.message("#{name} is not set.",
          "Set it in .env (development) or the environment, then run #{context.name} again.",)
      end
    end

    # The script being run: its name as typed from the app's root
    # (bin/setup_db), and the app's directory name, which SETUP.md's
    # container names use.
    Context = Data.define(:name, :app) do
      def self.for(script)
        path = File.expand_path(script)
        new(name: "bin/#{File.basename(path)}", app: File.basename(File.dirname(path, 2)))
      end

      # The first line says what failed; the next, what to do; the last,
      # if there's one, is the command to run.
      def message(what, todo = nil, command = nil)
        ["#{name}: #{what}", todo, ("  #{command}" if command)].compact.join("\n")
      end
    end
  end
end
