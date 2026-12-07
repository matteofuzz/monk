# Plan: LLM calls and an MCP endpoint (`Monk::Llm`, `Monk::Mcp`)

Status: planned 2026-12-07. Part a built 2026-12-07 on
`main_dev/v_0_33` (left: its "Done when"); part b not started. Two small opt-in modules, two releases,
both before Ruby 4.1 support (roadmap 14): `Monk::Llm` in 0.33.0,
`Monk::Mcp` in 0.34.0. Kept stupid simple: only the two basic cases.

- **a) LLM**: the app calls a model with its own key (translate,
  summarize, classify).
- **b) MCP**: a person's agent calls the app's `/mcp` endpoint to use its
  tools, as that person.

No gems: `ruby_llm` 2.2.3 and `mcp` 1.13.0 both raise
`Ractor::IsolationError` in a worker Ractor (tested 2026-12-07). Plain
`Net::HTTP` + JSON, as `Monk::Storage` and `Monk::Push` already do.

Step 0, before code: check the Anthropic, OpenAI-compatible and MCP
docs for the request shapes below; don't build from memory.

## a) `Monk::Llm` (0.33.0)

```ruby
# config/llm.rb
Monk::Llm.configure(accounts: { default: ENV["LLM_URL"] })

reply = Monk::Llm.chat(prompt: "Translate to Italian: ...",
                       system: "You are a translator.",   # optional
                       account: :default, model: nil, max_tokens: 1024)
reply.text    # String
reply.usage   # input and output tokens
reply.raw     # the provider's JSON
```

- **Accounts by URL**, like `MAIL_URL` and `STORAGE_URL`, parsed at boot
  (a bad URL fails the boot, the key never shows in errors):
  - `anthropic://KEY@api.anthropic.com?model=M`
  - `openai://KEY@api.openai.com/v1?model=M`: also any OpenAI-compatible
    provider (Mistral, Groq, OpenRouter, Ollama...).
  - `fake://`: answers with the prompt, for development and tests;
    refused in staging and production.
- **Errors**: two classes. `Monk::Llm::Error` for everything, and its
  subclass `Monk::Llm::BadRequest` for the ones retrying can't fix
  (4xx except 429: a wrong key, a bad request). In a job,
  `never_retry Monk::Llm::BadRequest`; the rest (429, 5xx, timeouts)
  retries with Jobs' backoff.
- **Where to call it**: in a job for anything slow; in the request only
  for very short calls. A guide pattern, not code.
- Files: `lib/monk/llm.rb`, `llm/url.rb`, `llm/formats.rb` (both formats
  and the fake), `llm/account.rb`, `llm/errors.rb`. Built: 399 lines.
- `monk add llm`: `config/llm.rb` (an unset `LLM_URL` is `fake://` in
  development and test), `LLM_URL` commented in the env example, one
  commented example route (`llm-translate`; the guide shows the job),
  its test.

**Tests**: a local fake HTTP server speaking both formats: text, usage,
each error class, a timeout. Calls made from a worker Ractor. URL
parsing. The generator. Suite with 0 skips.

**Done when**: a real call to Anthropic, OpenAI and a local Ollama, from
a job.

## b) `Monk::Mcp` (0.34.0)

```ruby
# app/tools/search_notes.rb
SearchNotes = Monk::Mcp.tool(
  name: "search_notes",
  description: "Search the person's notes",
  input: { query: { type: "string", required: true } },
) do |args, ctx|
  Note.search(ctx.subject, args[:query]).map(&:to_h)
end

# app/routes/mcp.rb
MCP = Monk::Mcp.server(name: "my_app", tools: [SearchNotes])

post("/mcp", allow_cross_origin: true) { mcp MCP }
```

- **The endpoint**: JSON-RPC over one `POST`, plain JSON replies, no
  sessions, no streaming. Methods: `initialize`, `ping`, `tools/list`,
  `tools/call`; notifications get 202. Anything else: method not found.
- **Tools**: a name, a description, the input fields, a block
  `(args, ctx)`. `ctx.subject` is who's acting: the tool checks
  permissions with it. The block returns a String or a Hash/Array
  (sent as JSON); a raised error becomes an error result for the agent.
- **Auth**: Bearer only. The `mcp` helper reads `Authorization: Bearer`,
  verifies it with `Monk::Auth`, and answers 401 without a valid one.
  An `Origin` header, when sent, must be the app's own.
- **Getting a token**: the scaffold adds a "Connect an agent" page:
  `Monk::Auth.split` of the person's session, shown once with the line
  to paste:
  `claude mcp add --transport http -s user my_app https://.../mcp --header "Authorization: Bearer ..."`.
  Revoking: "log out everywhere" (`Monk::Auth.revoke_all`).
- Files: `lib/monk/mcp.rb`, `mcp/handler.rb`. Target: about 250 lines.
- `monk add mcp` (needs `auth`): `app/tools/` with one example, the
  route, the connect page, a test.

**Tests**: each method, a tool call as a signed-in subject, 401
without a token, a raising tool, a bad request. From worker Ractors.

**Done when**: Claude Code, connected with a token to a deployed app,
lists and calls a tool as that person.

## Later, only when a real app asks

Streaming, multi-turn messages, tools for the app's own model (an
in-app assistant), a customer's own key, token labels and revoking one
token, OAuth (needed by claude.ai and Claude Desktop connectors),
embeddings.
