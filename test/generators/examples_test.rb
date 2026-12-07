require_relative "../test_helper"
require "pg"

# Every `# monk:example` block, uncommented in a generated app, works:
# docs/history/plan-scaffold.md decision 15. The app's own suite runs with a probe
# test per example, so an API change that breaks an example breaks this
# test instead of the first app that copies it.
class GeneratorsExamplesTest < Minitest::Test
  include GeneratorTestHelpers
  include PersistenceTestHelpers
  include RedisTestHelpers

  # The apps whose examples are checked, together every module. Two apps,
  # because with live bin/websocket_server runs live's handler, never the
  # chat example's -- and that way each transport is used by one.
  SUITES = {
    without_live: [%i[postgres redis mail llm auth mcp jobs websocket storage push], { transport: "redis" }],
    with_live: [%i[live presence pwa], { transport: "postgres" }],
  }.freeze

  # What each example does once uncommented, as test methods in the app.
  # `request` (defined below, in PROBE_HELPERS) goes through the booted APP.
  PROBES = {
    "postgres-model" => <<~RUBY,
      def test_postgres_model
        Monk::Persistence::Pg.checkout(:primary) do |conn|
          conn.exec("CREATE TABLE notes (id BIGSERIAL PRIMARY KEY, body TEXT NOT NULL)")
        end

        assert_equal 200, request("POST", "/notes", body: "hello").first
        status, body = request("GET", "/notes")

        assert_equal 200, status
        assert_equal ["hello"], JSON.parse(body)["notes"].map { |note| note["body"] }
      end
    RUBY
    "redis-cache" => <<~RUBY,
      def test_redis_cache
        Redis.new(url: Monk::Settings[:redis_url]).then { |redis| redis.del("cached:now") && redis.close }

        first = JSON.parse(request("GET", "/cached/now")[1])["now"]
        second = JSON.parse(request("GET", "/cached/now")[1])["now"]

        refute_nil first
        assert_equal first, second, "the second request reads the cached value"
      end
    RUBY
    "mail-welcome" => <<~RUBY,
      def test_mail_welcome
        assert_equal 200, request("POST", "/welcome", email: "ann@example.test", name: "Ann").first

        assert_includes File.read(File.expand_path("../log/test.log", __dir__)), %(subject="Welcome, Ann")
      end
    RUBY
    "llm-translate" => <<~RUBY,
      def test_llm_translate
        status, body = request("POST", "/translate", text: "Good morning", to: "Italian")

        assert_equal 200, status
        assert_equal "Good morning", JSON.parse(body)["translation"], "fake:// answers with the prompt"
        assert_equal 422, request("POST", "/translate", text: "Hi", to: "Klingon").first
      end
    RUBY
    "auth-routes" => <<~RUBY,
      def test_auth_routes
        status, body = request("GET", "/login")
        assert_equal 200, status
        assert_includes body, %(id="login")

        email = "probe-\#{rand(1_000_000)}@example.test"
        assert_equal 200, request("POST", "/auth/request", email: email).first
        token = File.read(File.expand_path("../log/test.log", __dir__)).scan(%r{/auth/callback/([\\w-]+)}).last.first

        status, _body, headers = request("GET", "/auth/callback/\#{token}")
        assert_equal 302, status
        used_status, _body, used_headers = request("GET", "/auth/callback/\#{token}")
        assert_equal [302, "/login"], [used_status, used_headers["location"]], "a used link goes back to the login page"
        cookies = Array(headers["set-cookie"]).to_h { |cookie| cookie.split(";").first.split("=", 2) }
        logged_in = { "HTTP_COOKIE" => cookies.map { |name, value| "\#{name}=\#{value}" }.join("; ") }
        assert_equal [200, %({"email":"\#{email}"})], request("GET", "/me", nil, logged_in).first(2)

        own = logged_in.merge("HTTP_X_CSRF_TOKEN" => cookies["csrf_token"])
        status, _body, own_headers = request("POST", "/auth/own", nil, own)
        assert_equal 200, status
        assert Array(own_headers["set-cookie"]).any? { |cookie| cookie.start_with?("session_token=") }
        assert_equal 403, request("POST", "/auth/own", nil, "HTTP_X_CSRF_TOKEN" => "x").first, "no session, no CSRF"

        csrf = logged_in.merge("HTTP_X_CSRF_TOKEN" => cookies["csrf_token"])
        status, _body, headers = request("POST", "/auth/logout", nil, csrf)
        assert_equal 302, status
        flash = Array(headers["set-cookie"]).find { |cookie| cookie.start_with?("flash=") }.split(";").first
        assert_includes request("GET", "/", nil, "HTTP_COOKIE" => flash)[1], "You&#39;re logged out."
        assert_equal 401, request("GET", "/me", nil, logged_in).first

        status, body = request("POST", "/auth/request", email: email)
        assert_equal 429, status, "one link per address a minute"
        assert_includes body, "A link was just sent"
        assert_equal 422, request("POST", "/auth/request", email: "").first
        assert_equal 429, request("POST", "/auth/request", email: email.upcase).first, "whatever its case"
        assert_equal 200, request("POST", "/auth/request", email: "other-\#{email}").first

        form = { "CONTENT_TYPE" => "application/x-www-form-urlencoded",
                 "rack.input" => StringIO.new("email=form-\#{email}") }
        status, body = request("POST", "/auth/request", nil, form)
        assert_equal 200, status
        assert_includes body, %(action="/auth/code")

        code = File.read(File.expand_path("../log/test.log", __dir__)).scan(/(\\d{6}) is your \\S+ code/).last.first
        wrong = format("%06d", (code.to_i + 1) % 1_000_000)
        status, body = request("POST", "/auth/code", email: "form-\#{email}", code: wrong)
        assert_equal 422, status
        assert_includes body, "That code is wrong"
        status, _body, headers = request("POST", "/auth/code", email: "form-\#{email}", code: code)
        assert_equal 302, status
        assert Array(headers["set-cookie"]).any? { |cookie| cookie.start_with?("session_token=") }
      ensure
        Monk::Auth.clear_login_requests!
      end
    RUBY
    "jobs-enqueue" => <<~RUBY,
      def test_jobs_enqueue
        status, body = request("POST", "/jobs/hello?name=Ann")

        assert_equal 200, status
        refute_nil JSON.parse(body)["enqueued"]
        assert_equal 1, Monk::Jobs.drain!
        assert_includes File.read(File.expand_path("../log/test.log", __dir__)), "Hello, Ann, from a background job"
      ensure
        Monk::Jobs.clear!
      end
    RUBY
    "jobs-recurring" => <<~RUBY,
      def test_jobs_recurring
        # With auth installed too, monk_auth_sweep is declared alongside.
        assert_includes Monk::Jobs.recurring_tasks.map(&:key), "hello_hourly"

        Monk::Jobs.run_scheduler!(at: Time.utc(2026, 10, 12, 8, 30))
        assert_equal :enqueued, Monk::Jobs.run_scheduler!(at: Time.utc(2026, 10, 12, 9))["hello_hourly"]
        assert_equal 1, Monk::Jobs.drain!
        assert_includes File.read(File.expand_path("../log/test.log", __dir__)), "Hello, cron, from a background job"
      ensure
        Monk::Jobs.clear!
      end
    RUBY
    "websocket-chat" => <<~RUBY,
      def test_websocket_chat
        skip "with live, bin/websocket_server runs live's handler" if File.exist?(File.expand_path("../config/live.rb", __dir__))

        # With auth the server refuses an anonymous socket: log in first.
        speaker, cookie = "guest", nil
        if defined?(Monk::Auth) && Monk::Auth.config
          speaker = "chat@example.test"
          cookie = "session_token=\#{Monk::Auth.redeem(Monk::Auth.request_login(speaker)[:token])[:token]}"
        end
        port = TCPServer.open("127.0.0.1", 0) { |server| server.addr[1] }
        pid = Process.spawn({ "WS_PORT" => port.to_s }, RbConfig.ruby, "-W0", "bin/websocket_server",
          chdir: File.expand_path("..", __dir__), out: File::NULL, err: File::NULL)
        socket = ws_connect(port, cookie: cookie)

        ws_send(socket, "hi")

        assert_equal "\#{speaker}: hi", ws_read(socket)
      ensure
        socket&.close
        Process.kill("TERM", pid) && Process.wait(pid) if pid
      end
    RUBY
    "storage-upload" => <<~'RUBY',
      def test_storage_upload
        assert_equal 422, request("POST", "/uploads", content_type: "image/svg+xml", byte_size: 10).first
        assert_equal 422, request("POST", "/uploads", content_type: "image/png", byte_size: 0).first

        upload = storage_upload(PNG)

        assert_match %r{\Atmp/[0-9a-f]{32}\z}, upload["key"]
        assert_equal ["image/png", PNG.bytesize], [Monk::Storage.head(upload["key"]).content_type,
                                                   Monk::Storage.head(upload["key"]).byte_size]
      end
    RUBY
    "storage-confirm" => <<~'RUBY',
      def test_storage_confirm
        key = storage_upload(PNG)["key"]
        status, body = request("POST", "/uploads/confirm", key: key)

        assert_equal 200, status
        media_key = JSON.parse(body)["key"]
        assert_equal key.sub("tmp/", "media/"), media_key
        assert_nil Monk::Storage.head(key), "the tmp/ file is deleted after the copy"
        assert_equal PNG, Monk::Storage.get(media_key)

        not_a_png = storage_upload("<svg onload=alert(1)>".b)["key"]
        assert_equal 422, request("POST", "/uploads/confirm", key: not_a_png).first
        assert_nil Monk::Storage.head(not_a_png), "a refused upload is deleted"
        assert_equal 422, request("POST", "/uploads/confirm", key: "media/../secret").first
        assert_equal 404, request("POST", "/uploads/confirm", key: "tmp/#{"0" * 32}").first
      end
    RUBY
    "storage-download" => <<~'RUBY',
      def test_storage_download
        key = storage_upload(PNG)["key"]
        media_key = JSON.parse(request("POST", "/uploads/confirm", key: key)[1])["key"]

        status, _body, headers = request("GET", "/#{media_key}")
        assert_equal 302, status
        status, body, headers = request("GET", headers["location"])

        assert_equal 200, status
        assert_equal "image/png", headers["content-type"]
        assert_equal PNG, body.b
        assert_equal 404, request("GET", "/media/not-a-key").first
      end
    RUBY
    "live-rule" => <<~RUBY,
      def test_live_rule
        assert Monk::Live.authorized?("7", "contacts:7")
        refute Monk::Live.authorized?("7", "contacts:8")
        refute Monk::Live.authorized?(nil, "contacts:")
      end
    RUBY
    "live-broadcast" => <<~RUBY,
      def test_live_broadcast
        AppWebSocket::REGISTRY.listen!
        port = Ractor::Port.new
        AppWebSocket::REGISTRY.register(:greeting, port)

        assert_equal 200, request("POST", "/greeting", text: "Hi all").first

        envelope = JSON.parse(Timeout.timeout(5) { port.receive })
        assert_equal %(<span id="greeting">Hi all</span>\\n), envelope["html"]
      ensure
        AppWebSocket::REGISTRY.unregister(:greeting, port) if port
        port&.close
      end
    RUBY
    "presence-dots" => <<~'RUBY',
      def test_presence_dots
        assert Monk::Live.authorized?("ann@example.test", "presence")
        refute Monk::Live.authorized?(nil, "presence")
        AppWebSocket::REGISTRY.listen!
        port = Ractor::Port.new
        AppWebSocket::REGISTRY.register(:presence, port)
        changes = { "ann@example.test" => { status: :away, last_seen_at: nil },
                    %(o"dd@example.test) => { status: :online, last_seen_at: nil } }

        AppPresence::CHANGED.call(changes)

        ops = JSON.parse(Timeout.timeout(5) { port.receive })["ops"]
        assert_equal ['[data-presence="ann@example.test"]', '[data-presence="o\\"dd@example.test"]'],
          ops.map { |op| op["target"] }
        assert_includes ops.first["html"], "presence-away"
        assert_includes ops.last["html"], %(data-presence="o&quot;dd@example.test")
      ensure
        AppWebSocket::REGISTRY.unregister(:presence, port) if port
        port&.close
      end
    RUBY
    "mcp-endpoint" => <<~RUBY,
      def test_mcp_endpoint
        session, = push_session
        call = { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: "who_am_i", arguments: {} } }

        status, body = request("POST", "/mcp", call, "HTTP_AUTHORIZATION" => "Bearer \#{session[:token]}")

        assert_equal 200, status
        assert_equal session[:subject], JSON.parse(body)["result"]["content"][0]["text"]
        assert_equal 401, request("POST", "/mcp", call).first, "a Bearer token only"
        assert_equal 405, request("GET", "/mcp").first
      end
    RUBY
    "mcp-connect" => <<~RUBY,
      def test_mcp_connect
        _session, env = push_session

        assert_equal 200, request("GET", "/mcp/connect", nil, env).first
        status, body = request("POST", "/mcp/connect", nil, env)
        token = body[/Bearer ([A-Za-z0-9_-]+)/, 1]

        assert_equal 200, status
        assert Monk::Auth.verify(token), "a session of its own"
        assert_equal 302, request("POST", "/mcp/disconnect", nil, env).first
        refute Monk::Auth.verify(token), "disconnected"
      end
    RUBY
    "push-subscribe" => <<~RUBY,
      def test_push_subscribe
        session, env = push_session
        subscription = push_subscription

        assert_equal 200, request("POST", "/push/subscription", subscription, env).first
        assert Monk::Push.subscribed?(session[:subject])
        assert_equal 422, request("POST", "/push/subscription", { endpoint: "nope" }, env).first
        assert_equal 401, request("POST", "/push/subscription", subscription).first, "signed in only"

        assert_equal 200, request("DELETE", "/push/subscription", { endpoint: subscription[:endpoint] }, env).first
        refute Monk::Push.subscribed?(session[:subject])
      end
    RUBY
    "push-notify" => <<~RUBY,
      def test_push_notify
        session, env = push_session
        Monk::Push.subscribe(session_token: session[:token], subscription: push_subscription)

        status, body = request("POST", "/push/test", nil, env)

        assert_equal [200, 1], [status, JSON.parse(body)["devices"]]
        assert_equal 403, request("POST", "/push/test", nil, env.except("HTTP_X_CSRF_TOKEN")).first
      ensure
        Monk::Jobs.clear!
      end
    RUBY
  }.freeze

  PROBE_HELPERS = <<~'RUBY'.freeze
    require "json"
    require "rack"
    require "socket"
    require "timeout"

    # A WebSocket client, just enough to talk to bin/websocket_server.
    def ws_connect(port, cookie: nil, deadline: Time.now + 20)
      socket = begin
        TCPSocket.new("127.0.0.1", port)
      rescue Errno::ECONNREFUSED
        raise if Time.now > deadline

        sleep 0.1
        retry
      end
      socket.write("GET / HTTP/1.1\r\nHost: localhost\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n" \
        "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: 13\r\n" \
        "Origin: http://localhost:9292\r\n#{"Cookie: #{cookie}\r\n" if cookie}\r\n")
      response = +""
      response << socket.readpartial(1024) until response.include?("\r\n\r\n")
      raise "no WebSocket upgrade: #{response.lines.first}" unless response.start_with?("HTTP/1.1 101")

      socket
    end

    # A client's text frame is masked (RFC 6455); a short one is enough here.
    def ws_send(socket, text)
      mask = Random.bytes(4)
      payload = text.b.bytes.each_with_index.map { |byte, index| byte ^ mask.getbyte(index % 4) }.pack("C*")
      socket.write([0x81, 0x80 | payload.bytesize].pack("CC") + mask + payload)
    end

    def ws_read(socket)
      _opcode, length = socket.read(2).bytes
      socket.read(length & 0x7f)
    end

    PNG = "\x89PNG\r\n\x1A\n\x00\x00\x00\rIHDR".b.freeze

    # storage-upload's route, then the browser's PUT to the link it signed
    # (a /_monk/storage path with the file backend). Returns its JSON.
    def storage_upload(bytes, content_type: "image/png")
      status, body = request("POST", "/uploads", content_type: content_type, byte_size: bytes.bytesize)
      raise "POST /uploads: #{status} #{body}" unless status == 200

      upload = JSON.parse(body)
      put = Rack::MockRequest.env_for(upload["url"], method: "PUT", input: bytes, "CONTENT_TYPE" => content_type)
      status, = APP.call(put)
      raise "PUT #{upload["url"]}: #{status}" unless status == 200

      upload
    end

    # A signed-in session, and the env a page's request carries with it:
    # the session and CSRF cookies, and the X-CSRF-Token header. Used by
    # every example that needs someone logged in, push's and mcp's.
    def push_session
      session = Monk::Auth.redeem(Monk::Auth.request_login("push-#{rand(1_000_000)}@example.test")[:token])
      csrf = Monk::Auth.csrf_token_for(session[:token])
      [session, { "HTTP_COOKIE" => "session_token=#{session[:token]}; csrf_token=#{csrf}", "HTTP_X_CSRF_TOKEN" => csrf }]
    end

    # What a browser's PushSubscription.toJSON() gives.
    def push_subscription
      key = OpenSSL::PKey::EC.generate("prime256v1")
      { endpoint: "https://push.example/send/#{rand(1_000_000)}", expirationTime: nil,
        keys: { p256dh: Monk::Push::Base64Url.encode(Monk::Push::Keys.raw_public(key)),
                auth: Monk::Push::Base64Url.encode(Random.bytes(16)) } }
    end

    # Monk reads params from the query string and JSON bodies. Returns
    # [status, body, headers].
    def request(method, path, json = nil, env = {})
      options = { method: method }
      options.merge!(input: JSON.generate(json), "CONTENT_TYPE" => "application/json") if json
      status, headers, body = APP.call(Rack::MockRequest.env_for(path, **options).merge(env))
      [status, body.join, headers]
    end
  RUBY

  def test_every_example_has_a_probe
    tags = SUITES.values.flat_map do |modules, options|
      with_new_app(*modules, options: options) { |dest| example_tags(dest) }
    end

    assert_equal PROBES.keys.sort, tags.uniq.sort
  end

  SUITES.each do |name, (modules, options)|
    define_method(:"test_every_example_works_uncommented_#{name}") do
      run_examples(modules, options)
    end
  end

  private

  def run_examples(modules, options)
    skip_unless_redis_available

    with_new_app(*modules, options: options) do |dest|
      uncomment_examples(dest)
      write_probes(dest)

      with_generated_database do |database|
        env = database.merge("REDIS_URL" => redis_test_url)
        out, status = run_generated_script(dest, "bin/setup_db", env)
        assert status.success?, out

        assert_generated_tests_pass(dest, env)
      end
    end
  end

  def write_probes(dest)
    body = [PROBE_HELPERS, *example_tags(dest).map { |tag| PROBES.fetch(tag) }].join("\n")
    File.write(File.join(dest, "test/examples_probe_test.rb"), <<~RUBY)
      require_relative "test_helper"

      class ExamplesProbeTest < Minitest::Test
      #{body.gsub(/^(?=.)/, "  ")}
      end
    RUBY
  end
end
