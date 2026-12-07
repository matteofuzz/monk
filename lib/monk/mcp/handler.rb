require "base64"
require "json"

module Monk
  module Mcp
    # One JSON-RPC message in, [HTTP status, result or error Hash (nil for
    # 202)] out. Answers both eras of the protocol on the same endpoint,
    # statelessly: a request whose params carry `_meta`'s protocol version
    # is the current one (2026-07-28: per-request version, checked
    # headers, server/discover); an `initialize`, or any request without
    # it, is the earlier one (2025-11-25 and its two predecessors:
    # initialize, ping). Plain module functions, called from a route on a
    # worker Ractor.
    module Handler
      CURRENT = "2026-07-28".freeze
      LEGACY = Ractor.make_shareable(%w[2025-11-25 2025-06-18 2025-03-26])
      SUPPORTED = Ractor.make_shareable([CURRENT, LEGACY.first])
      META_VERSION = :"io.modelcontextprotocol/protocolVersion"
      META_CAPABILITIES = :"io.modelcontextprotocol/clientCapabilities"
      # tools/list (current): the list changes only on deploy, and holds
      # only what this person may call.
      LIST_TTL_MS = 3_600_000

      INVALID_REQUEST = -32_600
      METHOD_NOT_FOUND = -32_601
      INVALID_PARAMS = -32_602
      HEADER_MISMATCH = -32_020
      UNSUPPORTED_VERSION = -32_022

      module_function

      # message: the parsed JSON body (Symbol keys); headers: a block
      # giving a request header by name.
      def call(server, message, context, &headers)
        unless message.is_a?(Hash) && message[:jsonrpc] == "2.0" && message[:method].is_a?(String)
          return error(400, nil, INVALID_REQUEST, "not a JSON-RPC 2.0 request")
        end
        return [202, nil] unless message.key?(:id)

        version = message.dig(:params, :_meta, META_VERSION) if message[:params].is_a?(Hash)
        if message[:method] != "initialize" && version
          current(server, message, version, context, headers)
        else
          legacy(server, message, context, headers)
        end
      end

      # --- 2026-07-28 ---

      def current(server, message, version, context, headers)
        id = message[:id]
        method = message[:method]
        header_version = headers.call("MCP-Protocol-Version")
        return error(400, id, HEADER_MISMATCH, "MCP-Protocol-Version header missing") unless header_version
        unless header_version == version
          return error(400, id, HEADER_MISMATCH, "Header mismatch: MCP-Protocol-Version header value " \
                                                 "'#{header_version}' does not match body value '#{version}'",)
        end
        unless version == CURRENT
          return error(400, id, UNSUPPORTED_VERSION, "Unsupported protocol version",
            data: { supported: SUPPORTED, requested: version },)
        end
        unless message.dig(:params, :_meta, META_CAPABILITIES).is_a?(Hash)
          return error(400, id, INVALID_PARAMS, "_meta is missing #{META_CAPABILITIES}")
        end

        mismatch = header_mismatch(message, headers)
        return error(400, id, HEADER_MISMATCH, mismatch) if mismatch

        result = case method
                 when "server/discover" then discover(server)
                 when "tools/list" then { tools: server.tools.values.map(&:definition), ttlMs: LIST_TTL_MS,
                                          cacheScope: "private", }
                 when "tools/call" then return call_tool(server, message, context, current: true)
                 else return error(404, id, METHOD_NOT_FOUND, "Method not found: #{method}")
                 end
        ok(id, result.merge(resultType: "complete"))
      end

      def header_mismatch(message, headers)
        sent = headers.call("Mcp-Method")
        return mismatch("Mcp-Method", sent, message[:method]) unless sent == message[:method]
        return unless message[:method] == "tools/call"

        name = decode(headers.call("Mcp-Name"))
        mismatch("Mcp-Name", name, message.dig(:params, :name)) unless name == message.dig(:params, :name)
      end

      def mismatch(header, sent, body)
        return "#{header} header missing" if sent.nil?

        "Header mismatch: #{header} header value '#{sent}' does not match body value '#{body}'"
      end

      # A header value that isn't plain ASCII comes as =?base64?...?=.
      def decode(value)
        return value unless value&.start_with?("=?base64?") && value.end_with?("?=")

        Base64.strict_decode64(value.delete_prefix("=?base64?").delete_suffix("?=")).force_encoding(Encoding::UTF_8)
      rescue ArgumentError
        value
      end

      def discover(server)
        result = { supportedVersions: SUPPORTED, capabilities: { tools: {} }, ttlMs: LIST_TTL_MS,
                   cacheScope: "private",
                   _meta: { "io.modelcontextprotocol/serverInfo": { name: server.name, version: server.version } }, }
        result[:instructions] = server.instructions if server.instructions
        result
      end

      # --- 2025-11-25 and before ---

      def legacy(server, message, context, headers)
        id = message[:id]
        header_version = headers.call("MCP-Protocol-Version")
        if header_version && !LEGACY.include?(header_version)
          return error(400, id, INVALID_REQUEST, "Unsupported MCP-Protocol-Version: #{header_version}")
        end

        case message[:method]
        when "initialize" then ok(id, initialize_result(server, message))
        when "ping" then ok(id, {})
        when "tools/list" then ok(id, { tools: server.tools.values.map(&:definition) })
        when "tools/call" then call_tool(server, message, context, current: false)
        else error(200, id, METHOD_NOT_FOUND, "Method not found: #{message[:method]}")
        end
      end

      # The client's version if this server speaks it, its latest
      # otherwise; the client disconnects if it can't use that one.
      def initialize_result(server, message)
        asked = message.dig(:params, :protocolVersion)
        result = { protocolVersion: LEGACY.include?(asked) ? asked : LEGACY.first, capabilities: { tools: {} },
                   serverInfo: { name: server.name, version: server.version }, }
        result[:instructions] = server.instructions if server.instructions
        result
      end

      # --- both ---

      # An unknown tool or arguments that aren't an object are the
      # protocol's errors; anything about the arguments' values, and the
      # tool's own failures, are results with isError, so the model can
      # read them and try again.
      def call_tool(server, message, context, current:)
        id = message[:id]
        params = message[:params].is_a?(Hash) ? message[:params] : {}
        tool = server.tools[params[:name]]
        return error(200, id, INVALID_PARAMS, "Unknown tool: #{params[:name]}") unless tool

        args = params.fetch(:arguments, {}) || {}
        return error(200, id, INVALID_PARAMS, "arguments must be an object") unless args.is_a?(Hash)

        result = run(tool, args, context)
        ok(id, current ? result.merge(resultType: "complete") : result)
      end

      def run(tool, args, context)
        problem = tool.argument_error(args)
        return failure("Invalid arguments: #{problem}") if problem

        content(tool.call(args, context))
      rescue ToolError => e
        failure(e.message)
      rescue StandardError => e
        Monk::Log.error("[mcp] tool=#{tool.name} failed=#{e.class}: #{e.message}")
        failure("The tool failed: an internal error")
      end

      def content(value)
        case value
        when Hash then { content: [text(JSON.generate(value))], structuredContent: value, isError: false }
        when Array then { content: [text(JSON.generate(value))], isError: false }
        when nil then { content: [], isError: false }
        else { content: [text(value.to_s)], isError: false }
        end
      end

      def failure(message) = { content: [text(message)], isError: true }
      def text(string) = { type: "text", text: string }

      def ok(id, result) = [200, { jsonrpc: "2.0", id: id, result: result }]

      def error(status, id, code, message, data: nil)
        error = { code: code, message: message }
        error[:data] = data if data
        [status, { jsonrpc: "2.0", id: id, error: error }]
      end
    end
  end
end
