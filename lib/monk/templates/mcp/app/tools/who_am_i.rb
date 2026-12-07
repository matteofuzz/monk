# A tool an agent can call (monk add mcp): a name, what it does for the
# agent to read, its input, and a block (args, ctx). ctx.subject is the
# person the agent acts for: every tool checks what they may see and do
# with it. The block returns a String, or a Hash or Array (sent as JSON);
# raise Monk::Mcp::ToolError, "message" for an error the agent should
# read. List each tool in the server, in app/routes/mcp.rb.
WhoAmI = Monk::Mcp.tool(name: "who_am_i", description: "The email of the person this agent acts for",
  read_only: true,) do |_args, ctx|
  ctx.subject
end

# One with input: each argument's JSON Schema type (string, integer,
# number, boolean, array, object), required: true for the ones it needs.
#
#   SearchNotes = Monk::Mcp.tool(name: "search_notes", description: "Search the person's notes",
#     input: { query: { type: "string", required: true, description: "words to find" } },
#     read_only: true,) do |args, ctx|
#     Note.where(owner: ctx.subject).select { |note| note[:body].include?(args[:query]) }
#   end
