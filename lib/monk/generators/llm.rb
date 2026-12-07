# Calling an LLM with the app's own key (Monk::Llm): fake:// in development
# and test, a provider account in production. No service, no migration.
Monk::Generator.define(:llm) do
  summary "Calling an LLM (fake:// in development and test)"
  installed_if "config/llm.rb"

  copy "config/llm.rb", role: :wiring
  copy "app/routes/llm.rb", role: :example
  copy "test/llm_test.rb", role: :test

  # Unset LLM_URL is fake:// in development and test: neither .env file
  # needs a line, and tests never call a real model.
  env :example, { "LLM_URL" => "anthropic://KEY@api.anthropic.com?model=claude-opus-5-5" }, commented: true

  setup_section "llm/setup.md"
  agents_section "llm/agents.md"
  production_env_section "llm/deploy/env.production"
  set_before_production "LLM_URL", "the provider account: anthropic:// or openai://, with its key and model"
  example "llm-translate", todo: "uncomment, and move slower calls into a job"
end
