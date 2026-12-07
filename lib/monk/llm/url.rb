require "uri"

module Monk
  module Llm
    # LLM_URL -> an Account. Runs once per account, from
    # Monk::Llm.configure in the main Ractor at boot, so a malformed URL
    # fails the boot rather than the first call (as Monk::Mail::URL).
    # Error messages redact the key: the URL is a secret.
    #
    #   anthropic://KEY@api.anthropic.com?model=claude-opus-5-5
    #   openai://KEY@api.openai.com/v1?model=gpt-5   (any OpenAI-compatible API)
    #   openai://localhost:11434/v1?model=llama3&tls=false   (Ollama, no key)
    #   fake://   (answers with the prompt; development and test only)
    module URL
      SUPPORTED = "anthropic://, openai://, fake://".freeze
      OPTIONS = Ractor.make_shareable(%w[model timeout tls])
      DEFAULT_TIMEOUT = 120
      DEFAULT_PATHS = Ractor.make_shareable({ anthropic: "", openai: "/v1" })

      module_function

      def parse(name, url)
        uri = URI.parse(url)
        format = uri.scheme&.downcase
        case format
        when "fake" then fake(name, uri, url)
        when "anthropic", "openai" then remote(name, format.to_sym, uri, url)
        else invalid!(url, "unsupported scheme #{uri.scheme.inspect}; supported: #{SUPPORTED}")
        end
      rescue URI::InvalidURIError
        invalid!(url, "not a valid URL (percent-encode / @ : in the key); expected e.g. " \
                      "anthropic://KEY@api.anthropic.com?model=claude-opus-5-5",)
      end

      def fake(name, uri, url)
        if Monk.env.staging? || Monk.env.production?
          invalid!(url, "fake:// answers with the prompt, never a model: not in #{Monk.env}")
        end

        model = options(uri, url)["model"] || "fake"
        Account.new(name: name, format: :fake, host: nil, port: nil, tls: false, path: "", key: nil,
          model: model.freeze, timeout: DEFAULT_TIMEOUT,)
      end

      def remote(name, format, uri, url)
        invalid!(url, "missing host") if uri.host.nil? || uri.host.empty?
        invalid!(url, "the key goes before the @ alone, with no user:") if uri.password

        options = options(uri, url)
        tls = tls?(options["tls"], uri.host, url)
        path = uri.path.chomp("/")
        Account.new(
          name: name, format: format, host: uri.host.freeze, port: uri.port || (tls ? 443 : 80), tls: tls,
          path: (path.empty? ? DEFAULT_PATHS.fetch(format) : path).freeze,
          key: decode(uri.user), model: options["model"]&.freeze, timeout: timeout(options["timeout"], url),
        )
      end

      def options(uri, url)
        options = URI.decode_www_form(uri.query || "").to_h
        unknown = options.keys - OPTIONS
        invalid!(url, "unknown option(s) #{unknown.join(", ")}; supported: #{OPTIONS.join(", ")}") if unknown.any?

        options
      end

      # tls=false sends the key and every prompt in clear: only to the
      # same machine or a host on the deploy's own network (a dot-less
      # name, a Compose service such as "ollama").
      def tls?(value, host, url)
        return true if value.nil? || value == "true"

        invalid!(url, "tls= is true or false") unless value == "false"
        unless %w[localhost 127.0.0.1 ::1 [::1]].include?(host) || !host.include?(".")
          invalid!(url, "tls=false only for localhost or a dot-less host on the deploy's own network")
        end

        false
      end

      def timeout(value, url)
        return DEFAULT_TIMEOUT if value.nil?

        invalid!(url, "timeout= is whole seconds, 1 or more") unless value.match?(/\A[1-9]\d*\z/)

        value.to_i
      end

      def decode(component)
        return nil if component.nil? || component.empty?

        URI.decode_uri_component(component).freeze
      end

      def invalid!(url, reason)
        raise InvalidLlmUrlError, "LLM URL #{redact(url).inspect}: #{reason}"
      end

      def redact(url)
        url.to_s.sub(%r{(://)[^@/]+@}, '\1***@')
      end
    end
  end
end
