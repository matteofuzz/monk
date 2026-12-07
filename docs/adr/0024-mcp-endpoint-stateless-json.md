# An MCP endpoint of Monk's own: one stateless JSON POST, Bearer tokens from Monk::Auth, both protocol versions

An app on Monk wants a person's agent (Claude Code, say) to call its tools as that person. The `mcp` gem can't serve that from where a Monk app runs code. Tested on Ruby 4.0.6 with mcp 1.13.0 (2026-12-07): a server built in the main Ractor can't be made shareable (its tools' blocks keep their `self`), and building one inside a worker Ractor raises `Ractor::IsolationError` (`MCP::Tool.define` sets class instance variables). Routes run on worker Ractors.

We decided that `Monk::Mcp` answers the protocol itself, at the size of the basic case:

- **The endpoint.** One `POST` route, JSON-RPC in and plain JSON out: no sessions, no streaming, no server-to-client requests. GET gets a 405.
- **Both protocol versions.** The 2026-07-28 revision dropped `initialize` and sessions for a per-request version in `_meta`, checked headers and `server/discover`. Clients released before it still send `initialize` (2025-11-25 and earlier). The handler tells them apart per message: a protocol version in `_meta` means the current version, anything else the earlier one. Both are stateless, so one endpoint serves both with little code.
- **Tools.** Frozen values whose block is a shareable Proc, checked when defined. The block gets `(args, ctx)`, and `ctx.subject` is who's acting. Arguments are checked at the top level (required, unknown, type); the tool checks the rest. `Monk::Mcp::ToolError` is a message for the agent; any other exception is logged and answered "an internal error".
- **Auth.** Bearer only, through `Monk::Auth`: a token is an ordinary session, made by `Monk::Auth.split` on a page the app writes, shown once, and revoked with the person's other sessions. The cookie is never read, and Monk's cross-origin check already refuses another site's browser.

The accepted cost: anything beyond tools (resources, prompts, sampling, notifications from the server, OAuth for claude.ai and Claude Desktop connectors, one token revoked on its own) is left until a real app needs it. Monk follows the protocol's changes itself.

## Considered Options

- The `mcp` gem (rejected: it can't run in a worker Ractor, see above)
- Only the 2026-07-28 revision (rejected: agents released before it, still in use, couldn't connect)
- OAuth 2.1 with discovery and dynamic client registration (deferred: Bearer tokens from Monk::Auth cover Claude Code; docs/history/plan-llm-mcp.md lists it as later)
- A token table of its own, with labels and per-token revoking (deferred: a session is already a revocable token)
- Full JSON Schema validation of arguments (rejected: a dependency for what a tool checks better itself)
