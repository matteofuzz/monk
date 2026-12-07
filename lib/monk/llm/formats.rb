module Monk
  module Llm
    # The wire formats: where a call goes, with which headers and body,
    # and how its answer becomes a Reply. Everything provider-specific
    # lives here. Plain module functions, so worker Ractors can call them.
    module Formats
      # Anthropic's Messages API (POST /v1/messages). max_tokens is
      # required there; 16000 keeps a non-streamed answer whole without
      # risking an HTTP timeout.
      module Anthropic
        VERSION = "2026-10-21".freeze
        DEFAULT_MAX_TOKENS = 16_000
        STOP_REASONS = { "end_turn" => :end, "stop_sequence" => :end, "max_tokens" => :max_tokens,
                         "refusal" => :refusal, }.freeze

        module_function

        def path(account) = "#{account.path}/v1/messages"

        def headers(account)
          { "x-api-key" => account.key.to_s, "anthropic-version" => VERSION }
        end

        def body(model:, prompt:, system:, max_tokens:)
          body = { model: model, max_tokens: max_tokens || DEFAULT_MAX_TOKENS,
                   messages: [{ role: "user", content: prompt }], }
          body[:system] = system if system
          body
        end

        # Only the text blocks: a model that thinks sends thinking blocks
        # first.
        def reply(json)
          text = Array(json["content"]).select { |block| block["type"] == "text" }.map { |block| block["text"] }.join
          usage = json["usage"] || {}
          Reply.new(text: text.freeze, usage: Usage.new(usage["input_tokens"], usage["output_tokens"]),
            stop_reason: STOP_REASONS.fetch(json["stop_reason"], :other), raw: json,)
        end
      end

      # OpenAI's Chat Completions (POST {base}/chat/completions), spoken
      # by most providers and local servers. max_tokens is sent only when
      # given: OpenAI's reasoning models refuse it.
      module OpenAI
        STOP_REASONS = { "stop" => :end, "length" => :max_tokens, "content_filter" => :refusal }.freeze

        module_function

        def path(account) = "#{account.path}/chat/completions"

        def headers(account)
          account.key ? { "authorization" => "Bearer #{account.key}" } : {}
        end

        def body(model:, prompt:, system:, max_tokens:)
          messages = []
          messages << { role: "system", content: system } if system
          messages << { role: "user", content: prompt }
          body = { model: model, messages: messages }
          body[:max_tokens] = max_tokens if max_tokens
          body
        end

        def reply(json)
          choice = Array(json["choices"]).first || {}
          usage = json["usage"] || {}
          Reply.new(text: choice.dig("message", "content").to_s.freeze,
            usage: Usage.new(usage["prompt_tokens"], usage["completion_tokens"]),
            stop_reason: STOP_REASONS.fetch(choice["finish_reason"], :other), raw: json,)
        end
      end

      # fake://: no network. The reply is the prompt, so a test can see
      # what was asked; tokens are counted as words.
      module Fake
        module_function

        def reply(model:, prompt:, system:, max_tokens:)
          json = Ractor.make_shareable({ "model" => model, "system" => system, "prompt" => prompt,
                                         "max_tokens" => max_tokens, })
          Reply.new(text: prompt.dup.freeze, usage: Usage.new(prompt.split.size, prompt.split.size),
            stop_reason: :end, raw: json,)
        end
      end

      module_function

      def for(account)
        account.format == :anthropic ? Anthropic : OpenAI
      end
    end
  end
end
