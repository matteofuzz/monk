require_relative "../test_helper"
require "pg"

# monk add mcp (docs/history/plan-llm-mcp.md, b): needs auth for its tokens; no
# service, no migration, no setting.
class GeneratorsMcpTest < Minitest::Test
  include GeneratorTestHelpers
  include PersistenceTestHelpers

  def test_writes_the_config_a_tool_and_the_commented_routes
    with_new_app(:mcp) do |dest|
      assert_equal template("mcp/config/mcp.rb"), generated(dest, "config/mcp.rb")
      assert_includes generated(dest, "app/tools/who_am_i.rb"), "WhoAmI = Monk::Mcp.tool("
      routes = generated(dest, "app/routes/mcp.rb")

      assert_includes routes, "# monk:example mcp-endpoint"
      assert_includes routes, "# monk:example mcp-connect"
      assert_includes routes, 'Monk::Mcp.server(name: "shop"', "the app's name"
      assert_empty routes.lines.grep(/\A[^#\n]/), "every line is a comment"
      assert_includes generated(dest, "app/views/mcp/connect.erb"), "-s user shop"
    end
  end

  def test_load_rb_loads_the_config_and_the_tools
    with_new_app(:mcp) do |dest|
      load_rb = generated(dest, "config/load.rb")

      assert_match(/auth mail llm mcp jobs/, load_rb)
      assert_match(/broadcasts jobs tools\]/, load_rb)
    end
  end

  def test_needs_auth
    with_new_app do |dest|
      result = add_modules(dest, :mcp)

      assert_includes result.modules.map { |entry| entry[:name] }, :auth
      assert_equal :mcp, result.modules.last[:name]
    end
  end

  def test_the_apps_own_tests_pass
    with_new_app(:mcp) do |dest|
      with_generated_database do |env|
        out, status = run_generated_script(dest, "bin/setup_db", env)
        assert status.success?, out

        assert_generated_tests_pass(dest, env)
      end
    end
  end
end
