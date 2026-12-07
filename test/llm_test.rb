require_relative "test_helper"
require_relative "support/fake_s3_server"
require "monk/llm"

# Monk::Llm against a provider stood up on loopback (FakeS3Server records
# each request and answers with canned responses): what's sent in each
# format, how each answer becomes a Reply or an error, and a call from a
# worker Ractor, where the LLM gems can't run.
class LlmTest < Minitest::Test
  ANTHROPIC_REPLY = {
    "content" => [{ "type" => "thinking", "thinking" => "" }, { "type" => "text", "text" => "Ciao" }],
    "stop_reason" => "end_turn", "usage" => { "input_tokens" => 12, "output_tokens" => 3 },
  }.freeze
  OPENAI_REPLY = {
    "choices" => [{ "message" => { "role" => "assistant", "content" => "Ciao" }, "finish_reason" => "length" }],
    "usage" => { "prompt_tokens" => 9, "completion_tokens" => 2 },
  }.freeze

  def teardown
    @provider&.stop
    Monk::Llm.reset!
  end

  # --- accounts ---

  def test_an_anthropic_url_becomes_an_account
    account = account_for("anthropic://sk-ant-123@api.anthropic.com?model=claude-opus-5-5&timeout=30")

    assert_equal :anthropic, account.format
    assert_equal "api.anthropic.com", account.host
    assert_equal 443, account.port
    assert account.tls
    assert_equal "", account.path
    assert_equal "sk-ant-123", account.key
    assert_equal "claude-opus-5-5", account.model
    assert_equal 30, account.timeout
  end

  def test_an_openai_url_defaults_its_base_path_to_v1_and_keeps_another
    assert_equal "/v1", account_for("openai://sk@api.openai.com?model=m").path
    assert_equal "/openai/v1", account_for("openai://gsk@api.groq.com/openai/v1/?model=m").path
  end

  def test_a_local_server_without_key_or_tls
    account = account_for("openai://localhost:11434/v1?model=llama3&tls=false")

    assert_nil account.key
    refute account.tls
    assert_equal 11_434, account.port
    refute account_for("openai://ollama:11434/v1?tls=false").tls
  end

  def test_tls_false_is_refused_for_a_host_outside_the_deploy
    error = assert_raises(Monk::Llm::InvalidLlmUrlError) { account_for("openai://sk@api.openai.com?tls=false") }

    assert_match(/tls=false only for localhost/, error.message)
  end

  def test_a_percent_encoded_key_is_decoded
    assert_equal "a/b@c", account_for("openai://a%2Fb%40c@api.example.com").key
  end

  def test_bad_urls_fail_the_boot_without_showing_the_key
    {
      "smtp://secret-key@host" => /unsupported scheme/,
      "anthropic://secret-key@api.anthropic.com?modle=x" => /unknown option\(s\) modle/,
      "anthropic://secret-key@api.anthropic.com?timeout=0" => /timeout= is whole seconds/,
      "anthropic://user:secret-key@api.anthropic.com" => /no user:/,
      "openai://secret-key@" => /missing host/,
    }.each do |url, reason|
      error = assert_raises(Monk::Llm::InvalidLlmUrlError, url) { account_for(url) }

      assert_match reason, error.message
      refute_includes error.message, "secret-key"
    end
  end

  def test_an_account_never_shows_its_key
    account = account_for("anthropic://sk-ant-secret@api.anthropic.com?model=m")

    refute_includes account.inspect, "sk-ant-secret"
    refute_includes account.to_s, "sk-ant-secret"
    assert_includes account.inspect, "[redacted]"
  end

  def test_an_empty_url_is_fake_in_development_and_test_and_fails_elsewhere
    assert_equal :fake, account_for(nil).format
    with_monk_env("development") { assert_equal :fake, account_for("").format }
    with_monk_env("production") do
      assert_raises(Monk::Llm::MissingLlmUrlError) { account_for(nil) }
      assert_raises(Monk::Llm::InvalidLlmUrlError) { account_for("fake://") }
    end
  end

  def test_configure_takes_a_hash_of_named_accounts
    assert_raises(ArgumentError) { Monk::Llm.configure(accounts: {}) }
    Monk::Llm.configure(accounts: { default: "fake://", "fast" => "fake://?model=quick" })

    assert_equal %i[default fast], Monk::Llm.config[:accounts].keys
    assert_equal :fast, Monk::Llm.config[:accounts][:fast].name
  end

  # --- chat, Anthropic ---

  def test_an_anthropic_call_and_its_reply
    configure_provider("anthropic", [[200, json_type, JSON.generate(ANTHROPIC_REPLY)]], model: "claude-opus-5-5")

    reply = with_log { Monk::Llm.chat(prompt: "Translate: Hi", system: "You translate to Italian.") }
    request = @provider.next_request

    assert_equal "POST", request.verb
    assert_equal "/v1/messages", request.target
    assert_equal "sk-test", request.headers["x-api-key"]
    assert_equal "2026-10-21", request.headers["anthropic-version"]
    assert_equal({ "model" => "claude-opus-5-5", "max_tokens" => 16_000, "system" => "You translate to Italian.",
                   "messages" => [{ "role" => "user", "content" => "Translate: Hi" }], },
      JSON.parse(request.body),)
    assert_equal "Ciao", reply.text
    assert_equal Monk::Llm::Usage.new(12, 3), reply.usage
    assert_equal :end, reply.stop_reason
    assert_equal "end_turn", reply.raw["stop_reason"]
  end

  def test_model_and_max_tokens_given_to_chat_win
    configure_provider("anthropic", [[200, json_type, JSON.generate(ANTHROPIC_REPLY)]], model: "claude-opus-5-5")

    with_log { Monk::Llm.chat(prompt: "Hi", model: "claude-haiku-5-5", max_tokens: 256) }
    body = JSON.parse(@provider.next_request.body)

    assert_equal "claude-haiku-5-5", body["model"]
    assert_equal 256, body["max_tokens"]
    refute body.key?("system")
  end

  # --- chat, OpenAI-compatible ---

  def test_an_openai_call_and_its_reply
    configure_provider("openai", [[200, json_type, JSON.generate(OPENAI_REPLY)]], model: "gpt-x", path: "/v1")

    reply = with_log { Monk::Llm.chat(prompt: "Translate: Hi", system: "You translate to Italian.") }
    request = @provider.next_request

    assert_equal "/v1/chat/completions", request.target
    assert_equal "Bearer sk-test", request.headers["authorization"]
    assert_equal({ "model" => "gpt-x", "messages" => [
      { "role" => "system", "content" => "You translate to Italian." },
      { "role" => "user", "content" => "Translate: Hi" },
    ], }, JSON.parse(request.body),)
    assert_equal "Ciao", reply.text
    assert_equal Monk::Llm::Usage.new(9, 2), reply.usage
    assert_equal :max_tokens, reply.stop_reason
  end

  def test_an_openai_call_without_a_key_sends_no_authorization
    @provider = FakeS3Server.new(responses: [[200, json_type, JSON.generate(OPENAI_REPLY)]])
    Monk::Llm.configure(accounts: { default: "openai://127.0.0.1:#{@provider.port}/v1?model=llama3&tls=false" })

    with_log { Monk::Llm.chat(prompt: "Hi", max_tokens: 50) }
    request = @provider.next_request

    assert_nil request.headers["authorization"]
    assert_equal 50, JSON.parse(request.body)["max_tokens"]
  end

  # --- failures ---

  def test_final_refusals_raise_bad_request_with_the_providers_message
    [400, 401, 403, 404, 413, 422].each do |status|
      body = JSON.generate("error" => { "type" => "x", "message" => "nope #{status}" })
      configure_provider("anthropic", [[status, json_type, body]], model: "m")

      error = assert_raises(Monk::Llm::BadRequest) { with_log { Monk::Llm.chat(prompt: "Hi") } }

      assert_match(/HTTP #{status}: nope #{status}/, error.message)
      refute_includes error.message, "sk-test"
      @provider.stop
    end
  end

  def test_busy_or_failing_providers_raise_a_retryable_error
    [429, 500, 503, 529].each do |status|
      configure_provider("openai", [[status, json_type, JSON.generate("error" => { "message" => "busy" })]],
        model: "m", path: "/v1",)

      error = assert_raises(Monk::Llm::Error) { with_log { Monk::Llm.chat(prompt: "Hi") } }

      refute_kind_of Monk::Llm::BadRequest, error
      assert_match(/HTTP #{status}: busy/, error.message)
      @provider.stop
    end
  end

  def test_a_proxys_error_page_is_a_retryable_error
    configure_provider("anthropic", [[502, { "content-type" => "text/html" }, "<html>Bad gateway</html>"]], model: "m")

    error = assert_raises(Monk::Llm::Error) { with_log { Monk::Llm.chat(prompt: "Hi") } }

    refute_kind_of Monk::Llm::BadRequest, error
    assert_match(/HTTP 502\z/, error.message)
  end

  def test_a_success_that_isnt_json_is_an_error
    configure_provider("anthropic", [[200, { "content-type" => "text/html" }, "<html>Hi</html>"]], model: "m")

    error = assert_raises(Monk::Llm::Error) { with_log { Monk::Llm.chat(prompt: "Hi") } }

    assert_match(/HTTP 200 with no JSON/, error.message)
  end

  def test_a_provider_that_never_answers_times_out
    @provider = FakeS3Server.new(silent: true)
    Monk::Llm.configure(accounts: { default: "openai://k@127.0.0.1:#{@provider.port}/v1?model=m&tls=false&timeout=1" })

    error = assert_raises(Monk::Llm::Error) { with_log { Monk::Llm.chat(prompt: "Hi") } }

    assert_match(/ReadTimeout/, error.message)
  end

  def test_a_closed_port_is_a_retryable_error
    port = TCPServer.open("127.0.0.1", 0) { |server| server.addr[1] }
    Monk::Llm.configure(accounts: { default: "openai://k@127.0.0.1:#{port}/v1?model=m&tls=false" })

    error = assert_raises(Monk::Llm::Error) { with_log { Monk::Llm.chat(prompt: "Hi") } }

    refute_kind_of Monk::Llm::BadRequest, error
  end

  def test_the_log_line_has_the_call_but_never_the_prompt_or_key
    configure_provider("anthropic", [[200, json_type, JSON.generate(ANTHROPIC_REPLY)]], model: "claude-opus-5-5")

    log = with_log do |dir|
      Monk::Llm.chat(prompt: "a secret prompt")
      File.read(Dir[File.join(dir, "*")].first)
    end

    assert_match(/\[llm\] account=default host=127.0.0.1 model=claude-opus-5-5 status=200 ms=\d+ in=12 out=3/, log)
    refute_includes log, "a secret prompt"
    refute_includes log, "sk-test"
  end

  # --- the caller's mistakes ---

  def test_chat_needs_configure_a_known_account_a_model_and_a_prompt
    assert_raises(Monk::Llm::NotConfiguredError) { Monk::Llm.chat(prompt: "Hi") }
    Monk::Llm.configure(accounts: { default: "anthropic://k@api.anthropic.com" })

    assert_raises(ArgumentError) { Monk::Llm.chat(prompt: "Hi", account: :other) }
    assert_match(/no model/, assert_raises(ArgumentError) { Monk::Llm.chat(prompt: "Hi") }.message)
    assert_raises(ArgumentError) { Monk::Llm.chat(prompt: "", model: "m") }
  end

  # --- fake ---

  def test_fake_answers_with_the_prompt_and_calls_nothing
    Monk::Llm.configure(accounts: { default: "fake://" })

    reply = Monk::Llm.chat(prompt: "Translate: Hi there", system: "Be brief")

    assert_equal "Translate: Hi there", reply.text
    assert_equal Monk::Llm::Usage.new(3, 3), reply.usage
    assert_equal "Be brief", reply.raw["system"]
    assert_equal "fake", reply.raw["model"]
  end

  # --- Ractors ---

  def test_a_call_from_a_worker_ractor
    configure_provider("anthropic", [[200, json_type, JSON.generate(ANTHROPIC_REPLY)]], model: "claude-opus-5-5")
    Monk::Llm.freeze_registry!

    assert Ractor.shareable?(Monk::Llm.config)
    reply = with_log do
      Monk::Settings.freeze_registry!
      Monk::Log.freeze_registry!
      Ractor.new { Monk::Llm.chat(prompt: "Hi") }.value
    end

    assert_equal "Ciao", reply.text
    assert Ractor.shareable?(reply)
  end

  private

  def account_for(url)
    Monk::Llm.configure(accounts: { default: url })
    Monk::Llm.config[:accounts][:default]
  end

  def configure_provider(format, responses, model:, path: "")
    @provider = FakeS3Server.new(responses: responses)
    Monk::Llm.configure(accounts: { default: "#{format}://sk-test@127.0.0.1:#{@provider.port}#{path}?" \
                                             "model=#{model}&tls=false" })
  end

  def json_type = { "content-type" => "application/json" }
end
