require_relative "../test_helper"

# monk add llm (docs/history/plan-llm-mcp.md, a): no service, no migration; an
# unset LLM_URL is fake:// in development and test.
class GeneratorsLlmTest < Minitest::Test
  include GeneratorTestHelpers

  def test_writes_the_llm_config
    with_new_app(:llm) do |dest|
      assert_equal template("llm/config/llm.rb"), generated(dest, "config/llm.rb")
      assert_includes generated(dest, "config/load.rb"), "llm", "config/load.rb already requires it"
    end
  end

  def test_env_lines_only_in_the_example_and_commented
    with_new_app(:llm) do |dest|
      refute File.exist?(File.join(dest, ".env")), "llm alone writes no .env"
      refute File.exist?(File.join(dest, ".env.test"))
      assert_includes generated(dest, ".env.example"), "# LLM_URL=anthropic://"
    end
  end

  def test_writes_the_example_commented
    with_new_app(:llm) do |dest|
      routes = generated(dest, "app/routes/llm.rb")

      assert_includes routes, "# monk:example llm-translate"
      assert_empty routes.lines.grep(/\A[^#\n]/), "every line is a comment"
    end
  end

  def test_needs_no_other_module_and_lists_what_to_set
    with_new_app do |dest|
      result = add_modules(dest, :llm)

      assert_equal([:llm], result.modules.map { |entry| entry[:name] })
      assert_empty result.services
      assert_equal(%w[LLM_URL], result.env.map { |entry| entry[:key] })
    end
  end

  def test_the_apps_own_tests_pass
    with_new_app(:llm) { |dest| assert_generated_tests_pass(dest) }
  end
end
