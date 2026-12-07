# The MCP endpoint and the page that connects an agent to it (monk add mcp).
#
# monk:example mcp-endpoint -- the endpoint agents call, with a Bearer token.
# # One POST, plain JSON, both MCP protocol versions. `mcp` answers 401
# # without a valid token (a session of Monk::Auth, from the page below);
# # the tools then act as its subject. GET gets a 405, as the protocol
# # asks. Add each new tool from app/tools/ to tools:.
# class App
#   MCP = Monk::Mcp.server(name: "{{app}}", tools: [WhoAmI])
#
#   post("/mcp") { mcp MCP }
#   get("/mcp") { mcp_not_allowed }
# end
# monk:end
#
# monk:example mcp-connect -- a page giving a signed-in person a token for their agent.
# # The token is a second session of theirs (Monk::Auth.split), shown once.
# # Disconnecting ends every session, this browser's too: log in again.
# class App
#   get("/mcp/connect") do
#     require_user!
#     @title = "Connect an agent"
#     render "mcp/connect"
#   end
#
#   post("/mcp/connect") do
#     require_csrf!
#     session = session_cookie_token && Monk::Auth.split(session_cookie_token)
#     halt(401) unless session
#     @title = "Connect an agent"
#     @token = session[:token]
#     @url = "#{Monk::Settings[:public_url]}/mcp"
#     render "mcp/connect"
#   end
#
#   post("/mcp/disconnect") do
#     require_csrf!
#     Monk::Auth.revoke_all(require_user!)
#     clear_session_cookie
#     redirect "/login", flash: "Every agent and browser is disconnected."
#   end
# end
# monk:end
