require "monk"
require "monk/llm"

# Calls an LLM with this app's own key: Monk::Llm.chat(prompt:, system:)
# returns a reply, its answer in .text. See docs/guides/llm.md in the
# monk repo. Loaded by config/load.rb.
Monk::Settings.configure do
  # The provider account. Unset in development and test means fake://
  # (the answer is the prompt, nothing is sent); anywhere else an unset
  # one fails the boot. e.g.
  # anthropic://KEY@api.anthropic.com?model=claude-opus-5-5, or
  # openai://KEY@api.openai.com/v1?model=... for any OpenAI-compatible API.
  optional :llm_url, default: ""
end

Monk::Llm.configure(accounts: { default: Monk::Settings[:llm_url] })
