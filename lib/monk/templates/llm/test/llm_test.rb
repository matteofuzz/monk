require_relative "test_helper"

# Monk::Llm is configured, and with LLM_URL unset tests use fake://: the
# answer is the prompt, and nothing is sent. SETUP.md, llm.
class LlmTest < Minitest::Test
  def test_a_call_answers_with_the_prompt_in_tests
    reply = Monk::Llm.chat(prompt: "Good morning", system: "Translate to Italian.")

    assert_equal "Good morning", reply.text
  end
end
