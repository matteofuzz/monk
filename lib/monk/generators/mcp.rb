# An MCP endpoint (Monk::Mcp): a person's agent calls the app's tools as
# that person, with a Bearer token from a "Connect an agent" page. Needs
# auth for the tokens. No service, no migration, no setting.
Monk::Generator.define(:mcp) do
  summary "An MCP endpoint: agents call the app's tools as a signed-in person"
  installed_if "config/mcp.rb"
  depends_on :auth

  copy "config/mcp.rb", role: :wiring
  copy "app/tools/who_am_i.rb", role: :example
  copy "app/routes/mcp.rb", role: :example, app_name: true
  copy "app/views/mcp/connect.erb", role: :view, app_name: true
  copy "test/mcp_test.rb", role: :test

  setup_section "mcp/setup.md"
  agents_section "mcp/agents.md"
  example "mcp-endpoint", todo: "uncomment, and list each tool from app/tools/ in the server"
  example "mcp-connect", todo: "uncomment: the page where a signed-in person gets a token for their agent"
end
