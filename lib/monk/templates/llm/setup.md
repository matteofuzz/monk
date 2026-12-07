## llm

In development and test `LLM_URL` is unset, so calls use `fake://`: the
answer is the prompt, nothing is sent and nothing is paid. To try a real
model in development, set `LLM_URL` in `.env`.

### Before production

Set `LLM_URL` to the provider account, with its key and model, e.g.
`anthropic://KEY@api.anthropic.com?model=claude-opus-5-5`, or
`openai://KEY@api.openai.com/v1?model=...` for any OpenAI-compatible API
(a local Ollama: `openai://localhost:11434/v1?model=llama3&tls=false`).
An unset `LLM_URL` fails the boot outside development and test.

### Check it works

1. `bundle exec rake test` runs `test/llm_test.rb`, a call to `fake://`.
2. By hand, in `bin/console`: `Monk::Llm.chat(prompt: "Say hi").text`.
3. The example: uncomment the `llm-translate` block in
   `app/routes/llm.rb`, restart `bin/server`, and call it:

   ```bash
   curl -X POST http://localhost:9292/translate -H "content-type: application/json" \
     -d '{"text": "Good morning", "to": "Italian"}'
   ```

   With `fake://` the translation is the text itself.
