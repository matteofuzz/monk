require "json"
require "net/http"
require "openssl"
require_relative "freeze_hooks"
require_relative "environment"
require_relative "log"
require_relative "llm/errors"
require_relative "llm/account"
require_relative "llm/url"
require_relative "llm/formats"

module Monk
  # Calling an LLM with the app's own key: translate, summarize, classify.
  # Opt-in: require "monk/llm" explicitly -- `require "monk"` alone does
  # not load this. Plain Net::HTTP and JSON, since the LLM gems can't run
  # in a worker Ractor (docs/adr/0023-llm-calls-with-own-http.md).
  module Llm
    OPEN_TIMEOUT = 10
    # Statuses retrying can't fix; any other failure is worth retrying.
    FINAL_STATUSES = [400, 401, 403, 404, 413, 422].freeze

    class << self
      # Typically, in config/llm.rb:
      #
      #   Monk::Llm.configure(accounts: { default: ENV["LLM_URL"] })
      #
      # Each URL is parsed here, so a bad one fails the boot. An unset or
      # empty one means fake:// in development and test, and raises
      # elsewhere: an app that forgot LLM_URL should find out at boot.
      def configure(accounts:)
        unless accounts.is_a?(Hash) && !accounts.empty?
          raise ArgumentError, "accounts: is a Hash of name => URL, e.g. { default: ENV[\"LLM_URL\"] }"
        end

        @config = { accounts: accounts.to_h { |name, url| [name.to_sym, account_for(name.to_sym, url)] } }
      end

      attr_reader :config

      # One prompt, one answer: a Reply with text, usage, stop_reason and
      # raw. Synchronous: the calling Ractor waits for the whole answer, so
      # anything slower than a short classification belongs in a job.
      # Raises BadRequest for a refusal retrying can't fix, Error for any
      # other failure.
      #
      #   Monk::Llm.chat(prompt: "Translate to Italian: #{text}").text
      def chat(prompt:, system: nil, account: :default, model: nil, max_tokens: nil)
        account = account_named(account)
        model ||= account.model
        raise ArgumentError, "no model: pass model:, or add ?model= to the #{account.name} account's URL" unless model
        raise ArgumentError, "prompt: is a non-empty String" unless prompt.is_a?(String) && !prompt.empty?

        fields = { model: model, prompt: prompt, system: system, max_tokens: max_tokens }
        return Formats::Fake.reply(**fields) if account.format == :fake

        format = Formats.for(account)
        post(account, model, format.path(account), format.headers(account), format.body(**fields))
          .then { |json| format.reply(json) }
      end

      # Called from Base#freeze! (Seam B), via Monk.freeze_hooks: a worker
      # Ractor can read only a shareable config.
      def freeze_registry!
        @config = Ractor.make_shareable(@config)
      end

      # Test-only: drops the current config. Not part of the app-facing API.
      def reset!
        @config = nil
      end

      private

      def account_named(name)
        raise NotConfiguredError, "call Monk::Llm.configure(accounts:) before Monk::Llm.chat" unless config

        config[:accounts].fetch(name.to_sym) do
          raise ArgumentError, "no LLM account #{name.inspect}; configured: #{config[:accounts].keys.join(", ")}"
        end
      end

      def account_for(name, url)
        return URL.parse(name, url) unless url.nil? || url.empty?
        return URL.parse(name, "fake://") if Monk.env.development? || Monk.env.test?

        raise MissingLlmUrlError,
          "the #{name} LLM account's URL is empty and this isn't development (MONK_ENV=#{Monk.env}): " \
          "set it, e.g. LLM_URL=anthropic://KEY@api.anthropic.com?model=claude-opus-5-5"
      end

      def post(account, model, path, headers, body)
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        response = request(account, path, headers, body)
        ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round
        json = parse(account, response)
        log(account, model, "status=#{response.code} ms=#{ms}#{usage_detail(json)}")
        fail!(account, response, json) unless response.is_a?(Net::HTTPSuccess)

        json
      end

      def request(account, path, headers, body)
        http = Net::HTTP.new(account.host, account.port)
        http.use_ssl = account.tls
        http.open_timeout = OPEN_TIMEOUT
        http.read_timeout = account.timeout
        http.write_timeout = account.timeout
        http.start do |connection|
          connection.post(path, JSON.generate(body), headers.merge("content-type" => "application/json"))
        end
      rescue IOError, SystemCallError, SocketError, Timeout::Error, OpenSSL::SSL::SSLError, Net::HTTPBadResponse,
             Net::ProtocolError => e
        log(account, nil, "failed=#{e.class}", level: :warn)
        raise Error, "LLM #{where(account)} failed: #{e.class}: #{e.message}"
      end

      # The answer's JSON, frozen; nil when it isn't JSON (a proxy's HTML
      # error page), which only an error status can explain.
      def parse(account, response)
        JSON.parse(response.body.to_s, freeze: true)
      rescue JSON::ParserError
        return nil unless response.is_a?(Net::HTTPSuccess)

        raise Error, "LLM #{where(account)} answered HTTP #{response.code} with no JSON"
      end

      def fail!(account, response, json)
        message = json.is_a?(Hash) && (json.dig("error", "message") || json["error"])
        detail = "LLM #{where(account)} failed: HTTP #{response.code}#{": #{message}" if message}"
        raise BadRequest, detail if FINAL_STATUSES.include?(response.code.to_i)

        raise Error, detail
      end

      def usage_detail(json)
        usage = json.is_a?(Hash) && json["usage"]
        return "" unless usage.is_a?(Hash)

        input = usage["input_tokens"] || usage["prompt_tokens"]
        output = usage["output_tokens"] || usage["completion_tokens"]
        " in=#{input} out=#{output}"
      end

      def where(account) = "#{account.name} (#{account.format}, #{account.host})"

      # One line per call, never the prompt nor the key.
      def log(account, model, detail, level: :info)
        Monk::Log.public_send(level, "[llm] account=#{account.name} host=#{account.host}" \
                                     "#{" model=#{model}" if model} #{detail}",)
      end
    end

    Monk.freeze_hooks << self
  end
end
