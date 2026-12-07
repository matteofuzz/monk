require_relative "test_helper"
require "monk/mcp"

# Monk::Mcp's tools and its handler, without HTTP: one JSON-RPC message
# in, a status and an answer out, for both protocol eras (2026-07-28 and
# 2025-11-25) on the same server.
class McpHandlerTest < Minitest::Test
  module Notes
    ALL = { "ann@x.test" => ["buy milk", "call bob"].freeze }.freeze

    def self.search(subject, query) = ALL.fetch(subject, []).grep(/#{Regexp.escape(query)}/)
  end

  SEARCH = Monk::Mcp.tool(name: "search_notes", description: "Search the person's notes", read_only: true,
    input: { query: { type: "string", required: true, description: "words to find" },
             limit: { type: "integer" }, },) do |args, ctx|
    { notes: Notes.search(ctx.subject, args[:query]).first(args[:limit] || 10) }
  end
  GREET = Monk::Mcp.tool(name: "greet", description: "Says hello") { |_args, ctx| "Hello #{ctx.subject}" }
  MISSING = Monk::Mcp.tool(name: "open_note", description: "Opens a note") do |_args, _ctx|
    raise Monk::Mcp::ToolError, "no such note"
  end
  BROKEN = Monk::Mcp.tool(name: "broken", description: "Fails") { |_args, _ctx| raise "database password in here" }
  SERVER = Monk::Mcp.server(name: "notes_app", version: "2.0", instructions: "Notes of the signed-in person.",
    tools: [SEARCH, GREET, MISSING, BROKEN],)
  ANN = Monk::Mcp::Context.new(subject: "ann@x.test")
  META = { "io.modelcontextprotocol/protocolVersion": "2026-07-28",
           "io.modelcontextprotocol/clientCapabilities": {}, }.freeze

  # --- tools ---

  def test_a_tools_input_becomes_a_json_schema_object
    assert_equal({ type: "object",
                   properties: { query: { type: "string", description: "words to find" }, limit: { type: "integer" } },
                   required: ["query"], additionalProperties: false, }, SEARCH.input_schema,)
    assert_equal({ name: "search_notes", description: "Search the person's notes", inputSchema: SEARCH.input_schema,
                   annotations: { readOnlyHint: true }, }, SEARCH.definition,)
    assert Ractor.shareable?(SERVER)
  end

  def test_bad_tools_fail_where_they_are_defined
    assert_raises(ArgumentError) { Monk::Mcp.tool(name: "has space", description: "x") { nil } }
    assert_raises(ArgumentError) { Monk::Mcp.tool(name: "x", description: "") { nil } }
    assert_raises(ArgumentError) { Monk::Mcp.tool(name: "x", description: "x", input: { a: { type: "date" } }) { nil } }
    assert_raises(ArgumentError) { Monk::Mcp.tool(name: "x", description: "x") }
    calls = []
    error = assert_raises(ArgumentError) { Monk::Mcp.tool(name: "counter", description: "x") { calls << 1 } }
    assert_match(/tool counter: its block can't be shared/, error.message)
    assert_raises(ArgumentError) { Monk::Mcp.server(name: "x", tools: [GREET, GREET]) }
  end

  def test_arguments_are_checked_at_the_top_level
    assert_nil SEARCH.argument_error({ query: "milk" })
    assert_equal "missing query", SEARCH.argument_error({})
    assert_equal "unknown color", SEARCH.argument_error({ query: "milk", color: "red" })
    assert_equal "limit must be an integer", SEARCH.argument_error({ query: "milk", limit: "3" })
  end

  # --- 2025-11-25 ---

  def test_legacy_initialize_answers_the_clients_version_or_its_own
    status, answer = legacy("initialize", protocolVersion: "2025-06-18", capabilities: {},
      clientInfo: { name: "c", version: "1" },)

    assert_equal 200, status
    assert_equal({ protocolVersion: "2025-06-18", capabilities: { tools: {} },
                   serverInfo: { name: "notes_app", version: "2.0" }, instructions: "Notes of the signed-in person.", },
      answer[:result],)
    assert_equal "2025-11-25", legacy("initialize", protocolVersion: "2030-01-01")[1][:result][:protocolVersion]
  end

  def test_notifications_get_202_and_no_body
    assert_equal [202, nil], handle({ jsonrpc: "2.0", method: "notifications/initialized" })
  end

  def test_legacy_ping_tools_list_and_an_unknown_method
    assert_equal({ jsonrpc: "2.0", id: 1, result: {} }, legacy("ping")[1])
    assert_equal(%w[search_notes greet open_note broken], legacy("tools/list")[1][:result][:tools].map { it[:name] })
    assert_equal [200, -32_601], code(legacy("resources/list"))
  end

  def test_legacy_rejects_a_header_version_it_doesnt_speak
    status, answer = legacy("tools/list", headers: { "MCP-Protocol-Version" => "1999-01-01" })

    assert_equal 400, status
    assert_equal(-32_600, answer[:error][:code])
  end

  def test_a_call_returns_text_or_structured_content
    hash = legacy("tools/call", name: "search_notes", arguments: { query: "milk" })[1][:result]
    assert_equal({ content: [{ type: "text", text: '{"notes":["buy milk"]}' }],
                   structuredContent: { notes: ["buy milk"] },
                   isError: false, }, hash,)
    text = legacy("tools/call", name: "greet")[1][:result]
    assert_equal({ content: [{ type: "text", text: "Hello ann@x.test" }], isError: false }, text)
  end

  def test_the_tools_failures_are_results_the_agent_can_read
    invalid = legacy("tools/call", name: "search_notes", arguments: { limit: 2 })[1][:result]
    assert_equal({ content: [{ type: "text", text: "Invalid arguments: missing query" }], isError: true }, invalid)
    assert_equal "no such note", legacy("tools/call", name: "open_note")[1][:result][:content][0][:text]

    log = with_log do |dir|
      broken = legacy("tools/call", name: "broken")[1][:result]
      assert_equal({ content: [{ type: "text", text: "The tool failed: an internal error" }], isError: true }, broken)
      File.read(File.join(dir, "test.log"))
    end
    assert_match(/\[mcp\] tool=broken failed=RuntimeError: database password in here/, log)
  end

  def test_an_unknown_tool_or_arguments_not_an_object_are_protocol_errors
    assert_equal({ code: -32_602, message: "Unknown tool: nope" }, legacy("tools/call", name: "nope")[1][:error])
    assert_equal(-32_602, legacy("tools/call", name: "greet", arguments: [1])[1][:error][:code])
  end

  def test_a_message_that_isnt_json_rpc
    assert_equal [400, -32_600], code(handle({ jsonrpc: "1.0", id: 1, method: "ping" }))
    assert_equal 400, handle({ id: 1 }).first
  end

  # --- 2026-07-28 ---

  def test_discover
    status, answer = current("server/discover")

    assert_equal 200, status
    assert_equal({ resultType: "complete", supportedVersions: %w[2026-07-28 2025-11-25],
                   capabilities: { tools: {} }, ttlMs: 3_600_000, cacheScope: "private",
                   _meta: { "io.modelcontextprotocol/serverInfo": { name: "notes_app", version: "2.0" } },
                   instructions: "Notes of the signed-in person.", }, answer[:result],)
  end

  def test_tools_list_and_call_carry_result_type
    list = current("tools/list")[1][:result]
    assert_equal ["complete", 3_600_000, "private"], list.values_at(:resultType, :ttlMs, :cacheScope)
    assert_equal 4, list[:tools].size

    call = current("tools/call", { name: "greet", arguments: {} }, mcp_name: "greet")[1][:result]
    assert_equal({ content: [{ type: "text", text: "Hello ann@x.test" }], isError: false, resultType: "complete" },
      call,)
  end

  def test_the_headers_must_match_the_body
    assert_header_error(/MCP-Protocol-Version header missing/, "tools/list", headers: { "MCP-Protocol-Version" => nil })
    assert_header_error(/MCP-Protocol-Version header value '2025-11-25' does not match/, "tools/list",
      headers: { "MCP-Protocol-Version" => "2025-11-25" },)
    assert_header_error(/Mcp-Method header missing/, "tools/list", headers: { "Mcp-Method" => nil })
    assert_header_error(%r{Mcp-Method header value 'tools/call' does not match body value 'tools/list'}, "tools/list",
      headers: { "Mcp-Method" => "tools/call" },)
    assert_header_error(/Mcp-Name header missing/, "tools/call", { name: "greet" })
    assert_header_error(/Mcp-Name header value 'search_notes'/, "tools/call", { name: "greet" },
      mcp_name: "search_notes",)
  end

  def test_a_base64_mcp_name_is_decoded
    status, = current("tools/call", { name: "greet" }, mcp_name: "=?base64?#{["greet"].pack("m0")}?=")

    assert_equal 200, status
  end

  def test_a_version_it_doesnt_speak_lists_the_ones_it_does
    meta = META.merge("io.modelcontextprotocol/protocolVersion": "2027-01-01")
    status, answer = handle(request("tools/list", { _meta: meta }),
      "MCP-Protocol-Version" => "2027-01-01", "Mcp-Method" => "tools/list",)

    assert_equal 400, status
    assert_equal({ code: -32_022, message: "Unsupported protocol version",
                   data: { supported: %w[2026-07-28 2025-11-25], requested: "2027-01-01" }, }, answer[:error],)
  end

  def test_missing_client_capabilities_and_unknown_methods
    meta = META.except(:"io.modelcontextprotocol/clientCapabilities")
    status, answer = handle(request("tools/list", { _meta: meta }),
      "MCP-Protocol-Version" => "2026-07-28", "Mcp-Method" => "tools/list",)
    assert_equal [400, -32_602], [status, answer[:error][:code]]

    assert_equal [404, -32_601], code(current("ping"))
  end

  private

  def code((status, answer)) = [status, answer[:error][:code]]

  def request(method, params = nil)
    message = { jsonrpc: "2.0", id: 1, method: method }
    message[:params] = params if params
    message
  end

  def handle(message, headers = {})
    Monk::Mcp::Handler.call(SERVER, message, ANN) { |name| headers[name] }
  end

  def legacy(method, headers: {}, **params)
    handle(request(method, params.empty? ? nil : params), headers)
  end

  def current(method, params = {}, mcp_name: nil, headers: {})
    sent = { "MCP-Protocol-Version" => "2026-07-28", "Mcp-Method" => method, "Mcp-Name" => mcp_name }.merge(headers)
    handle(request(method, params.merge(_meta: META)), sent)
  end

  def assert_header_error(pattern, method, params = {}, mcp_name: nil, headers: {})
    status, answer = current(method, params, mcp_name: mcp_name, headers: headers)

    assert_equal [400, -32_020], [status, answer[:error][:code]], answer.inspect
    assert_match pattern, answer[:error][:message]
  end
end
