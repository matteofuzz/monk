# LLM calls over Monk's own HTTP: accounts by URL, two wire formats, one call

An app on Monk wants to call a model with its own key: translate, summarize, classify. The gems that do it can't run where a Monk app runs code. Tested on Ruby 4.0.6 (2026-12-07): `ruby_llm` 2.2.3 raises `Ractor::IsolationError` on its global `@config` from a worker Ractor, and on `Configuration.@defaults` even with a configuration built inside the Ractor; it also memoizes ~94 values at class level, autoloads with Zeitwerk and goes through Faraday. A route and a job both run on worker Ractors, so it could run only in a process's main Ractor. Monk already speaks HTTPS from worker Ractors with plain `Net::HTTP` (`Monk::Storage`, `Monk::Push`).

We decided that `Monk::Llm` makes the calls itself, and stays at the size of the basic case. Accounts are URLs, as `MAIL_URL` and `STORAGE_URL`, parsed at boot into frozen values with the key redacted from every message. The scheme names a wire format, not a vendor: `anthropic://` (the Messages API) and `openai://` (Chat Completions, which most providers and local servers speak: Mistral, Groq, OpenRouter, Ollama, vLLM), plus `fake://`, which answers with the prompt, for development and test (an unset URL there; refused in staging and production). One call, `Monk::Llm.chat(prompt:, system:)`, returns the text, the token usage, why the model stopped and the provider's JSON. Two errors: `BadRequest` for what retrying can't fix (4xx except 429), and its parent `Error` for the rest, so a job lists `never_retry Monk::Llm::BadRequest` and retries the rest with Jobs' backoff. Each call opens its own connection and waits for the whole answer, so slow calls go in a job.

The accepted cost is that anything beyond one prompt and one answer (a conversation, streaming, tools, images, a customer's own key) is the app's, through `reply.raw` and its own requests, until a real app needs it from Monk; and that Monk follows the two formats' changes itself.

## Considered Options

- `ruby_llm`, or another LLM gem (rejected: it can't run in a worker Ractor, see above)
- An official SDK per provider (rejected: one gem per provider, none checked against Ractors, and the formats are small)
- One adapter per vendor (rejected: most vendors speak the OpenAI format; the scheme names the format)
- Streaming, conversations, tools and a tool loop from the start (deferred: the basic case doesn't need them; docs/history/plan-llm-mcp.md lists them as later)
- Keep-alive connections per Ractor (deferred: a call's latency is the model's, not the TLS handshake's)
