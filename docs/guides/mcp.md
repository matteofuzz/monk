# An MCP endpoint: `Monk::Mcp`

`Monk::Mcp` lets a person's agent, such as Claude Code, call the app's
tools as that person: search their notes, add a task. One `POST /mcp`
route, a Bearer token per agent. Opt-in: `require "monk/mcp"`, or
`monk add mcp` (which adds `auth` too).

It answers the protocol itself, because the `mcp` gem can't run in a
worker Ractor (ADR 0024). It speaks both the current MCP version
(2026-07-28) and the earlier one (2025-11-25), so older agents connect
too.

## Tools

A tool is a constant, one per file in `app/tools/` (loaded after jobs,
before the routes):

```ruby
# app/tools/search_notes.rb
SearchNotes = Monk::Mcp.tool(
  name: "search_notes",
  description: "Search the person's notes; returns each note's id and text",
  input: { query: { type: "string", required: true, description: "words to find" },
           limit: { type: "integer" } },
  read_only: true,
) do |args, ctx|
  Note.where(owner: ctx.subject).select { |note| note[:body].include?(args[:query]) }.first(args[:limit] || 10)
end
```

- **`name`**: letters, digits, `_`, `-`, `.`; up to 128.
- **`description`**: what the agent reads to choose the tool. Say what
  it does and what it returns.
- **`input`**: each argument's JSON Schema. `type` is one of `string`,
  `integer`, `number`, `boolean`, `array`, `object`. Anything else JSON
  Schema allows (`description`, `enum`, `items`) is passed on as is.
  `required: true` marks the ones it needs.
- **`read_only: true`**: tells the agent it changes nothing, so it may
  call it without asking.
- **The block** gets `args` (Symbol keys) and `ctx`. `ctx.subject` is the
  person the agent acts for (their email with `Monk::Auth`).
- **It returns** a String (sent as text), a Hash (sent as JSON and as
  structured content) or an Array (sent as JSON).

Before the block runs, the arguments are checked: required ones are
there, there are no unknown ones, and each one has its type. The agent
gets "Invalid arguments: missing query" and can try again. The block
checks the rest: ranges, formats, and above all what `ctx.subject` may
see and change. **A tool is an endpoint**: never trust an id in `args`
without checking whose it is.

The block runs on a worker Ractor, so it can't use mutable state from
outside it. A block that does fails when the tool is defined, naming the
tool. Read from constants or the database instead.

## The endpoint

```ruby
# app/routes/mcp.rb
class App
  MCP = Monk::Mcp.server(name: "my_app", tools: [SearchNotes],
    instructions: "Notes of the signed-in person.") # optional

  post("/mcp") { mcp MCP }
  get("/mcp") { mcp_not_allowed }
end
```

`mcp` reads the `Authorization: Bearer` header and checks it with
`Monk::Auth`. Without a valid token it answers 401, with
`WWW-Authenticate: Bearer`. The session cookie is never read: an agent
isn't a browser. A request from another site's browser gets Monk's usual
403.

What it answers:

- **2026-07-28:** `server/discover`, `tools/list`, `tools/call`. It checks
  the `MCP-Protocol-Version`, `Mcp-Method` and `Mcp-Name` headers against
  the body (400 when they differ). An unknown method gets a 404.
- **2025-11-25 and earlier:** `initialize`, `ping`, `tools/list`,
  `tools/call`.
- **Notifications** get a 202 and no body. There are no sessions and no
  streams.

## Errors

| What happened | The agent gets |
|---|---|
| bad arguments (missing, unknown, wrong type) | a result with `isError: true`, "Invalid arguments: ..." |
| `raise Monk::Mcp::ToolError, "no such note"` | a result with `isError: true` and that message |
| any other exception | a result with `isError: true`, "The tool failed: an internal error"; the log has the exception |
| an unknown tool | JSON-RPC error `-32602` |

## Tokens

The agent's token is a session of the person's, made by
`Monk::Auth.split` from their browser session. `monk add mcp` writes the
page, as the commented `mcp-connect` example:

- **`GET /mcp/connect`**: a button, for a signed-in person.
- **`POST /mcp/connect`**: shows the token once, in the line to paste:

  ```bash
  claude mcp add --transport http -s user my_app https://my-app.example/mcp \
    --header "Authorization: Bearer TOKEN"
  ```

- **`POST /mcp/disconnect`**: `Monk::Auth.revoke_all`, which ends every
  session, agents' and browsers' alike.

The token lasts as sessions do (`session_ttl`, renewed while it's used;
`session_max_age` caps it). An agent left unused past `session_ttl` needs
a new token.

## Logging

One line per call:

```
[mcp] method=tools/call tool=search_notes status=200 ms=12
```

The arguments are never logged; a tool's own exception is, with its
class and message.

## Tests

Call a tool directly:

```ruby
reply = SearchNotes.call({ query: "milk" }, Monk::Mcp::Context.new(subject: "ann@example.test"))
```

To go through the endpoint, POST the JSON-RPC message with an
`Authorization: Bearer` header holding a token from
`Monk::Auth.redeem(Monk::Auth.request_login(email)[:token])[:token]`.

## Not here

Resources, prompts, server-to-client requests, streaming, OAuth (which
claude.ai and Claude Desktop connectors need), and revoking one token on
its own. See `docs/history/plan-llm-mcp.md`, "Later".
