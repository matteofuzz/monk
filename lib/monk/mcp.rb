require "json"
require_relative "context"
require_relative "log"
require_relative "mcp/tool"
require_relative "mcp/handler"

module Monk
  # An MCP endpoint: a person's agent (Claude Code, say) calls the app's
  # tools, as that person. Opt-in: require "monk/mcp" explicitly. One
  # stateless POST route answering plain JSON, for both the current
  # protocol (2026-07-28) and the earlier one (2025-11-25); its own
  # handler, since the mcp gem can't run in a worker Ractor
  # (docs/adr/0024-mcp-endpoint-stateless-json.md).
  module Mcp
    # Who's acting: the signed-in person the Bearer token belongs to.
    Context = Data.define(:subject)

    # The app's tools, by name, and what the server says about itself.
    Server = Data.define(:name, :version, :instructions, :tools)

    # Raised by a tool for a message meant for the agent ("no such note"):
    # the call answers with it as an error result. Any other exception is
    # logged and answered "an internal error".
    class ToolError < StandardError
    end

    class NotConfiguredError < StandardError
    end

    class << self
      # The endpoint's server, usually a constant in app/routes/mcp.rb:
      #
      #   MCP = Monk::Mcp.server(name: "my_app", tools: [SearchNotes])
      #
      # instructions: optional, a hint for the agent on how to use the tools.
      def server(name:, tools:, version: "1.0", instructions: nil)
        by_name = tools.to_h { |tool| [tool.name, tool] }
        duplicated = tools.map(&:name).tally.select { |_name, count| count > 1 }.keys
        raise ArgumentError, "tool name(s) #{duplicated.join(", ")} used twice" unless duplicated.empty?

        Ractor.make_shareable(Server.new(name: name.to_s, version: version.to_s, instructions: instructions,
          tools: by_name,))
      end
    end

    # In every route, with require "monk/mcp".
    module Helpers
      # Answers one MCP message as the person whose Bearer token came with
      # it (Monk::Auth sessions, the same tokens as everywhere else): 401
      # without a valid one. Only the Authorization header, never the
      # session cookie: an agent isn't a browser.
      #
      #   post("/mcp") { mcp MCP }
      def mcp(server)
        unless Monk.const_defined?(:Auth) && Monk::Auth.respond_to?(:verified_session)
          raise Mcp::NotConfiguredError, "Monk::Mcp needs Monk::Auth for its Bearer tokens: require \"monk/auth\""
        end

        token = bearer_token
        subject = token && Monk::Auth.verified_session(token, renew: true)&.fetch(:subject)
        unless subject
          headers["www-authenticate"] = "Bearer"
          halt 401, "a Bearer token is needed"
        end

        mcp_answer(server, Mcp::Context.new(subject: subject))
      end

      # GET and DELETE on the endpoint: clients of the earlier protocol
      # try them, and must get a 405.
      #
      #   get("/mcp") { mcp_not_allowed }
      def mcp_not_allowed
        headers["allow"] = "POST"
        halt 405, ""
      end

      private

      def mcp_answer(server, context)
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        code, body = Mcp::Handler.call(server, params, context) { |name| header(name) }
        ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round
        Monk::Log.info("[mcp] method=#{params[:method]}#{" tool=#{params.dig(:params, :name)}" if
          params[:method] == "tools/call" && params[:params].is_a?(Hash)} status=#{code} ms=#{ms}")
        halt 202, "" if code == 202

        self.status = code
        json(body)
      end
    end
  end

  Context.include(Mcp::Helpers)
end
