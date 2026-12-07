# Loads everything the app runs on: the settings, each Monk module's config,
# then the app's own code under app/. Required by config.ru and the tests;
# it never boots the app itself (that's config.ru's Monk.boot).
require_relative "settings"

# Each Monk module's config, if this app has it (`monk add <module>` writes
# it), in Monk's fixed order: a module's config may rely on the ones
# before it. Nothing to edit here when a module is added.
%w[persistence redis auth mail llm mcp jobs websocket live presence storage pwa push].each do |name|
  path = File.expand_path("#{name}.rb", __dir__)
  require path if File.exist?(path)
end

# The app's code, one directory per role, in the order they call each
# other: presenters read models, helpers, mailers and broadcasts use both,
# jobs call all of them, and so do tools (monk add mcp), which the routes
# list. Everything is loaded here, before Monk.boot freezes the app --
# nothing can be loaded later from a worker Ractor.
#
# The order only matters for code that runs while a file loads (a
# superclass, a constant in a class body, a Monk::Context.include): such a
# file require_relative's what it needs first. Code inside methods runs
# later, so it may use any role, even one loaded after it. See Monk's
# docs/guides/scaffolding.md, "Where code goes".
%w[models presenters helpers mailers broadcasts jobs tools].each do |role|
  Dir[File.expand_path("../app/#{role}/**/*.rb", __dir__)].sort.each { |file| require file }
end

# With jobs (monk add jobs), the schedules of recurring jobs. Last, because
# each one names a job class from app/jobs/.
recurring = File.expand_path("recurring.rb", __dir__)
require recurring if File.exist?(recurring)

# With websocket (monk add websocket), every process that loads this file
# can broadcast (bin/server, bin/jobs, bin/console, the tests), so its
# transport is started here, once everything above has declared its
# databases.
AppWebSocket.start! if defined?(AppWebSocket)
