require_relative "test_helper"
require "json"
require "monk/auth"
require "monk/mcp"

# The /mcp route an app writes, through a frozen app on a worker Ractor:
# the Bearer token decides who's acting, the session cookie never does,
# another site's browser is refused, and GET gets a 405.
class McpEndpointTest < Minitest::Test
  include PersistenceTestHelpers
  include AuthDatabaseTest

  DB_NAME = :mcp_endpoint_test_db

  WHOAMI = Monk::Mcp.tool(name: "whoami", description: "Who's calling") { |_args, ctx| ctx.subject }
  SERVER = Monk::Mcp.server(name: "app", tools: [WHOAMI])

  def setup
    super
    setup_auth_tables(DB_NAME)
    @app = Class.new(Monk::Base) do
      post("/mcp") { mcp SERVER }
      get("/mcp") { mcp_not_allowed }
    end
    quietly { @app.freeze! }
    @token = Monk::Auth.redeem(Monk::Auth.request_login("ann@x.test")[:token])[:token]
  end

  def test_a_tool_runs_as_the_person_whose_token_came_with_the_call
    status, headers, body = post(call_whoami, "HTTP_AUTHORIZATION" => "Bearer #{@token}")

    assert_equal 200, status
    assert_equal "application/json", headers["content-type"]
    assert_equal "ann@x.test", JSON.parse(body)["result"]["content"][0]["text"]
  end

  def test_the_current_protocol_through_the_route
    message = { jsonrpc: "2.0", id: 1, method: "server/discover",
                params: { _meta: { "io.modelcontextprotocol/protocolVersion" => "2026-07-28",
                                   "io.modelcontextprotocol/clientCapabilities" => {}, } }, }
    status, _, body = post(message, "HTTP_AUTHORIZATION" => "Bearer #{@token}",
      "HTTP_MCP_PROTOCOL_VERSION" => "2026-07-28", "HTTP_MCP_METHOD" => "server/discover",)

    assert_equal 200, status
    assert_equal "complete", JSON.parse(body)["result"]["resultType"]
  end

  def test_no_token_an_unknown_one_or_only_the_cookie_get_401
    [{}, { "HTTP_AUTHORIZATION" => "Bearer nope" }, { "HTTP_COOKIE" => "session_token=#{@token}" }].each do |extra|
      status, headers, = post(call_whoami, extra)

      assert_equal 401, status, extra.inspect
      assert_equal "Bearer", headers["www-authenticate"]
    end
  end

  def test_a_revoked_token_gets_401
    Monk::Auth.revoke(@token)

    assert_equal 401, post(call_whoami, "HTTP_AUTHORIZATION" => "Bearer #{@token}").first
  end

  def test_another_sites_browser_is_refused
    status, = post(call_whoami, "HTTP_AUTHORIZATION" => "Bearer #{@token}", "HTTP_ORIGIN" => "https://evil.test",
      "HTTP_HOST" => "app.test",)

    assert_equal 403, status
  end

  def test_a_notification_gets_202
    status, _, body = post({ jsonrpc: "2.0", method: "notifications/initialized" },
      "HTTP_AUTHORIZATION" => "Bearer #{@token}",)

    assert_equal [202, ""], [status, body]
  end

  def test_get_gets_405
    status, headers, = Ractor.new(@app) { |app| app.call("REQUEST_METHOD" => "GET", "PATH_INFO" => "/mcp") }.value

    assert_equal 405, status
    assert_equal "POST", headers["allow"]
  end

  private

  def call_whoami = { jsonrpc: "2.0", id: 7, method: "tools/call", params: { name: "whoami", arguments: {} } }

  # Through a worker Ractor, as bin/server runs a request.
  def post(message, extra)
    env = { "REQUEST_METHOD" => "POST", "PATH_INFO" => "/mcp", "CONTENT_TYPE" => "application/json",
            "rack.input" => StringIO.new(JSON.generate(message)), }.merge(extra)
    with_log do
      Monk::Settings.freeze_registry!
      Monk::Log.freeze_registry!
      Ractor.new(@app, Ractor.make_shareable(env.except("rack.input")), JSON.generate(message)) do |app, base, body|
        status, headers, chunks = app.call(base.merge("rack.input" => StringIO.new(body)))
        [status, headers, chunks.join]
      end.value
    end
  end
end
