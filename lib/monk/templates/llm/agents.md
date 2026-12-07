## llm

**Where:** `config/llm.rb` (from `LLM_URL`); calls in routes or jobs.

**Main calls:** `Monk::Llm.chat(prompt:, system:, model:, max_tokens:)`
returns a reply: `.text`, `.usage` (`input_tokens`, `output_tokens`),
`.stop_reason` (`:end`, `:max_tokens`, `:refusal`, `:other`), `.raw` (the
provider's JSON).

**Test:** `test/llm_test.rb`. Tests use `fake://` (an unset `LLM_URL`):
the answer is the prompt, so assert on what was asked.

**Pitfalls:**
- `chat` waits for the whole answer: only short calls in a request;
  anything slower in a job.
- `Monk::Llm::BadRequest` (a wrong key, an unknown model, a prompt too
  long) never succeeds on retry: `never_retry Monk::Llm::BadRequest` in a
  job. Any other `Monk::Llm::Error` is worth retrying.
- Check `.stop_reason`: `:max_tokens` means the answer was cut.
- Never put a user's text in `system:`: it goes in `prompt:`.

**Examples:** `llm-translate` in `app/routes/llm.rb`.
