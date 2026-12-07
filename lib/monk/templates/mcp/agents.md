## mcp

**Where:** tools in `app/tools/` (one constant each), listed in the
server in `app/routes/mcp.rb`, which also has the endpoint (`post("/mcp")
{ mcp MCP }`) and the "Connect an agent" page.

**Main calls:** `Monk::Mcp.tool(name:, description:, input:, read_only:)
{ |args, ctx| }`; `Monk::Mcp.server(name:, tools:, instructions:)`.
`args` has Symbol keys; `ctx.subject` is the person the agent acts for.
Return a String, or a Hash or Array (sent as JSON).

**Test:** `test/mcp_test.rb`: call a tool directly,
`Tool.call(args, Monk::Mcp::Context.new(subject: "a@b.test"))`.

**Pitfalls:**
- A tool is an endpoint: check what `ctx.subject` may see and change,
  as in a route. Never trust an id in `args` alone.
- `raise Monk::Mcp::ToolError, "..."` for a message the agent should
  read; any other exception is logged and the agent only sees "an
  internal error".
- The block can't use mutable state from outside it (worker Ractors):
  read from constants or the database.
- The description is what the agent reads to choose a tool: say what it
  does and returns. `read_only: true` when it changes nothing.

**Examples:** `mcp-endpoint`, `mcp-connect` in `app/routes/mcp.rb`.
