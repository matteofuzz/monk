module Monk
  module Llm
    # A call that failed: the network, a timeout, the provider busy or
    # down (429, 5xx, Anthropic's 529), or an answer that isn't JSON.
    # Worth retrying, so a job retries it with Jobs' backoff.
    class Error < StandardError
    end

    # A call the provider refused for good (4xx except 429: a wrong key,
    # an unknown model, a bad request, a prompt too long). Retrying the
    # same call can't fix it: in a job, `never_retry Monk::Llm::BadRequest`.
    class BadRequest < Error
    end

    class InvalidLlmUrlError < StandardError
    end

    class MissingLlmUrlError < StandardError
    end

    class NotConfiguredError < StandardError
    end
  end
end
