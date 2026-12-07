require "monk"
require "monk/mcp"

# An MCP endpoint: a person's agent (Claude Code, say) calls this app's
# tools as that person, with a Bearer token from the "Connect an agent"
# page. Tools in app/tools/, the endpoint in app/routes/mcp.rb. See
# docs/guides/mcp.md in the monk repo. Loaded by config/load.rb.
