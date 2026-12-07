require_relative "test_helper"

# Monk::Mcp is loaded and the example tool answers as the person it acts
# for. SETUP.md, mcp.
class McpTest < Minitest::Test
  def test_who_am_i_answers_with_the_subject
    assert_equal "ann@example.test", WhoAmI.call({}, Monk::Mcp::Context.new(subject: "ann@example.test"))
  end
end
