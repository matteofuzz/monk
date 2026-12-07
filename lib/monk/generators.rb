require_relative "generator"

# Monk's own modules, one generator each (docs/adr/0017), in dependency
# order only for readability: the registry resolves dependencies itself.
%w[base postgres redis mail llm auth mcp jobs websocket live presence storage pwa push deploy].each do |name|
  require_relative "generators/#{name}"
end
