module Monk
  module Llm
    # One provider account, from an LLM_URL: which wire format it speaks
    # (:anthropic, :openai or :fake), where (host, port, tls, base path),
    # with which key, and its defaults. Frozen, with frozen Strings, so a
    # worker Ractor can read it.
    Account = Data.define(:name, :format, :host, :port, :tls, :path, :key, :model, :timeout) do
      # The key is a secret: never in an inspect, a log line or an error.
      def inspect
        "#<Monk::Llm::Account #{name} #{format}://#{host}#{":#{port}" if port}#{path} " \
          "model=#{model.inspect} key=#{key ? "[redacted]" : "none"}>"
      end
      alias_method :to_s, :inspect
    end

    # What a provider answered: the text, the tokens it counted, why it
    # stopped (:end, :max_tokens, :refusal or :other) and its whole JSON,
    # frozen, for anything else it sent.
    Reply = Data.define(:text, :usage, :stop_reason, :raw)

    Usage = Data.define(:input_tokens, :output_tokens)
  end
end
