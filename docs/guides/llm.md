# Calling an LLM: `Monk::Llm`

`Monk::Llm` calls a model with the app's own key: translate a text,
summarize a thread, classify a message. One prompt in, one answer out.
Opt-in: `require "monk/llm"`, or `monk add llm`.

It speaks HTTP itself, because the LLM gems can't run in a worker Ractor
(ADR 0023).

## Accounts

One URL per account, usually one account, from `LLM_URL`:

```ruby
# config/llm.rb (monk add llm writes it)
Monk::Llm.configure(accounts: { default: Monk::Settings[:llm_url] })
```

The scheme names the format the provider speaks:

| URL | For |
|---|---|
| `anthropic://KEY@api.anthropic.com?model=claude-opus-5-5` | Anthropic's API |
| `openai://KEY@api.openai.com/v1?model=...` | OpenAI, and any OpenAI-compatible API: Mistral, Groq (`api.groq.com/openai/v1`), OpenRouter (`openrouter.ai/api/v1`)... |
| `openai://localhost:11434/v1?model=llama3&tls=false` | a local server with no key (Ollama, vLLM, llama.cpp) |
| `fake://` | no network: the answer is the prompt |

- **Options:** `model` (the default for calls that don't pass one),
  `timeout` (seconds to wait for the answer, 120 by default) and
  `tls=false`, only for `localhost` or a dot-less host on the deploy's
  own network (a Compose service such as `ollama`).
- **The key** goes before the `@`. An `@`, `/` or `:` in it is written
  `%40`, `%2F` or `%3A`.
- **Unset**, the URL means `fake://` in development and test, and fails
  the boot anywhere else. `fake://` itself is refused in staging and
  production.
- A bad URL fails the boot. The key never shows in an error, a log line
  or `inspect`.

Several accounts, for a cheaper model on easy work:

```ruby
Monk::Llm.configure(accounts: {
  default: Monk::Settings[:llm_url],
  fast: Monk::Settings[:llm_fast_url],
})
Monk::Llm.chat(prompt: text, account: :fast)
```

## The call

```ruby
reply = Monk::Llm.chat(
  prompt: "Good morning",                       # the user's text
  system: "Translate to Italian. Answer with the translation only.",
  model: nil,                                   # the account's ?model= when nil
  max_tokens: 1_000,                            # optional
  account: :default,
)
reply.text         # "Buongiorno"
reply.usage        # input_tokens, output_tokens
reply.stop_reason  # :end, :max_tokens (cut short), :refusal, :other
reply.raw          # the provider's JSON, frozen
```

- `system:` is the app's instruction; the user's text goes in `prompt:`,
  never in `system:`.
- `max_tokens` caps the answer. Anthropic needs one: 16,000 when not
  given. With `openai://` it's sent only when given, because OpenAI's
  reasoning models refuse it.
- Anything the call doesn't cover (images, tools, a conversation,
  provider options) is a request of the app's own: `reply.raw` shows the
  provider's JSON.

## Where to call it

`chat` waits for the whole answer, so the worker Ractor that calls it
waits too, seconds to minutes. In a request, only short calls (a
classification, a few words); anything slower in a job:

```ruby
class SummarizeThread < Monk::Job
  never_retry Monk::Llm::BadRequest

  def self.perform(thread_id)
    thread = ChatThread.find(thread_id)
    reply = Monk::Llm.chat(system: "Summarize this conversation in three lines.", prompt: thread[:transcript])
    ChatThread.update(thread_id, summary: reply.text)
    # with Live: publish the summary to the thread's topic
  end
end
```

## Errors

- `Monk::Llm::BadRequest`: the provider refused for good (400, 401, 403,
  404, 413, 422): a wrong key, an unknown model, a prompt too long.
  Retrying the same call fails the same way.
- `Monk::Llm::Error`, its parent: anything else (429, 5xx, a timeout, no
  connection, an answer that isn't JSON). Worth retrying.

The message has the provider's own explanation, never the key. In a job,
`never_retry Monk::Llm::BadRequest`: the rest retries with Jobs' backoff.
In a route, rescue `Monk::Llm::Error` and answer something useful.

## Logging

One line per call in the app's log, never the prompt nor the key:

```
INFO [llm] account=default host=api.anthropic.com model=claude-opus-5-5 status=200 ms=1840 in=52 out=17
```

## Tests

With `LLM_URL` unset, tests use `fake://`: the answer is the prompt, so a
test asserts on what was asked, and nothing is sent or paid:

```ruby
assert_equal "Good morning", Monk::Llm.chat(prompt: "Good morning").text
reply.raw["system"]  # the system: the call sent
```

## Costs and privacy

- Every call is paid per token: `reply.usage` has the counts. A limit per
  person (calls a day, tokens a month) is the app's, in its own table.
- The prompt goes to the provider: check what its terms say about
  keeping and training on it before sending people's data.
