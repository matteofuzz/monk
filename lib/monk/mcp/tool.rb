require_relative "../shareability"

module Monk
  module Mcp
    TYPES = Ractor.make_shareable({ "string" => [String], "integer" => [Integer], "number" => [Numeric],
                                    "boolean" => [TrueClass, FalseClass], "array" => [Array], "object" => [Hash], })
    NAME = /\A[A-Za-z0-9_.-]{1,128}\z/

    # One tool: its name, what it does, the JSON Schema of its input, and
    # the block that runs it with (args, ctx). The same shape
    # Monk::Llm could take for the app's own model. Frozen, its block a
    # shareable Proc, so every worker Ractor can call it.
    Tool = Data.define(:name, :title, :description, :input_schema, :read_only, :block) do
      def call(args, ctx) = block.call(args, ctx)

      # Its entry in tools/list.
      def definition
        entry = { name: name, description: description, inputSchema: input_schema }
        entry[:title] = title if title
        entry[:annotations] = { readOnlyHint: true } if read_only
        entry
      end

      # What's wrong with these arguments, or nil: required fields there,
      # no unknown ones, and each one's top-level type. The tool checks
      # the rest itself.
      def argument_error(args)
        properties = input_schema[:properties]
        missing = input_schema[:required].select { |key| args[key.to_sym].nil? }
        return "missing #{missing.join(", ")}" unless missing.empty?

        unknown = args.keys.map(&:to_s) - properties.keys.map(&:to_s)
        return "unknown #{unknown.join(", ")}" unless unknown.empty?

        args.each do |key, value|
          type = properties[key.to_sym][:type]
          next if value.nil? || TYPES.fetch(type).any? { |klass| value.is_a?(klass) }

          return "#{key} must be #{type == "integer" ? "an" : "a"} #{type}"
        end
        nil
      end
    end

    class << self
      # A tool, usually a constant in app/tools/:
      #
      #   SearchNotes = Monk::Mcp.tool(name: "search_notes", description: "Search the person's notes",
      #     input: { query: { type: "string", required: true } }, read_only: true) do |args, ctx|
      #     Note.search(ctx.subject, args[:query]).map(&:to_h)
      #   end
      #
      # input: maps each argument to its JSON Schema (type: one of
      # string, integer, number, boolean, array, object, plus anything
      # else JSON Schema allows: description, enum, items...), and
      # required: true for the ones that must be given. The block gets
      # the arguments with Symbol keys and ctx (ctx.subject: who's
      # acting); it can't close over mutable state, so a bad one fails
      # here, naming the tool.
      def tool(name:, description:, input: {}, title: nil, read_only: false, &block)
        raise ArgumentError, "tool name #{name.inspect}: 1-128 of A-Z a-z 0-9 _ - ." unless name.to_s.match?(NAME)
        raise ArgumentError, "tool #{name}: description: is a non-empty String" if description.to_s.empty?
        raise ArgumentError, "tool #{name}: a block (args, ctx) runs it" unless block

        Ractor.make_shareable(Tool.new(name: name.to_s, title: title, description: description,
          input_schema: input_schema(name, input), read_only: read_only, block: shareable(name, block),))
      end

      private

      def input_schema(name, input)
        properties = input.to_h do |key, spec|
          type = spec[:type].to_s
          raise ArgumentError, "tool #{name}: #{key}'s type: is one of #{TYPES.keys.join(", ")}" unless TYPES.key?(type)

          [key.to_sym, spec.except(:required).merge(type: type)]
        end
        required = input.select { |_key, spec| spec[:required] }.keys.map(&:to_s)
        { type: "object", properties: properties, required: required, additionalProperties: false }
      end

      def shareable(name, block)
        Ractor.shareable_proc(&block)
      rescue Ractor::IsolationError, ArgumentError => e
        raise ArgumentError, Monk::Shareability.explain("tool #{name}: its block can't be shared with worker " \
                                                        "Ractors: #{e.message}")
      end
    end
  end
end
