# Plan: LLM calls and an MCP endpoint (`Monk::Llm`, `Monk::Mcp`)

Status: done. Part a released in 0.33.0, part b in 0.34.0 (both
2026-12-07); each one's "Done when", a check on a deployed app, is left
(roadmap 12 and 13). Two small opt-in modules, two releases,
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

**Built** (2026-12-07, ADR 0024, `docs/guides/mcp.md`). Left: the "Done
when" check on a deployed app.

```ruby
# app/tools/search_notes.rb
SearchNotes = Monk::Mcp.tool(
  name: "search_notes",
  description: "Search the person's notes",
  input: { query: { type: "string", required: true } },
  read_only: true,
) do |args, ctx|
  Note.search(ctx.subject, args[:query]).map(&:to_h)
end

# app/routes/mcp.rb
MCP = Monk::Mcp.server(name: "my_app", tools: [SearchNotes])

post("/mcp") { mcp MCP }
get("/mcp") { mcp_not_allowed }
```

- **The endpoint**: JSON-RPC over one `POST`, plain JSON replies, no
  sessions, no streaming; notifications get 202, GET gets 405. Two
  protocol versions on the same route, told apart per message:
  - **2026-07-28** (a protocol version in `params._meta`):
    `server/discover`, `tools/list`, `tools/call`. The
    `MCP-Protocol-Version`, `Mcp-Method` and `Mcp-Name` headers must
    match the body (400, `-32020`); another version gets 400, `-32022`,
    with the supported ones; an unknown method 404. Results carry
    `resultType: "complete"`; `tools/list` and `server/discover` say
    `cacheScope: "private"`, `ttlMs` one hour.
  - **2025-11-25 and earlier** (anything else): `initialize` (answers the
    client's version if it's one of 2025-11-25, 2025-06-18, 2025-03-26,
    2025-11-25 otherwise), `ping`, `tools/list`, `tools/call`.
- **Tools**: a name, a description, the input fields, `read_only:`, a
  block `(args, ctx)`, made a shareable Proc when defined (a block over
  mutable state fails there). `ctx.subject` is who's acting. Arguments
  are checked first (required, unknown, top-level type). The block
  returns a String, or a Hash/Array (sent as JSON); `Monk::Mcp::ToolError`
  becomes an error result with its message, any other exception an
  error result saying "an internal error", logged.
- **Auth**: Bearer only. The `mcp` helper reads `Authorization: Bearer`,
  verifies it with `Monk::Auth`, and answers 401 with
  `WWW-Authenticate: Bearer` without a valid one. Never the cookie.
  Monk's cross-origin check refuses another site's browser (403).
- **Getting a token**: the scaffold adds a "Connect an agent" page:
  `Monk::Auth.split` of the person's session, shown once with the line
  to paste:
  `claude mcp add --transport http -s user my_app https://.../mcp --header "Authorization: Bearer ..."`.
  Revoking: "disconnect every agent" (`Monk::Auth.revoke_all`).
- Files: `lib/monk/mcp.rb`, `mcp/handler.rb`, `mcp/tool.rb`: 375 lines.
- `monk add mcp` (needs `auth`): `app/tools/` (a new role in
  `config/load.rb`, after jobs) with `who_am_i`, the commented
  `mcp-endpoint` and `mcp-connect` examples, the connect page, a test.

**Tests**: each method of both versions, the header checks, a tool call
as a signed-in subject, 401 without a token, with an unknown or revoked
one, or with only the cookie, 403 from another site, a raising tool, a
bad request. The endpoint from worker Ractors; the examples uncommented
in a generated app.

**Done when**: Claude Code, connected with a token to a deployed app,
lists and calls a tool as that person.

## Later, only when a real app asks

Streaming, multi-turn messages, tools for the app's own model (an
in-app assistant), a customer's own key, token labels and revoking one
token, OAuth (needed by claude.ai and Claude Desktop connectors),
embeddings.
