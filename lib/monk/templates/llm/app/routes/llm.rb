# Routes that call an LLM (monk add llm).
#
# monk:example llm-translate -- translate a short text
# # A short call can run in the request, as here: the worker waits for
# # the answer. Anything slower belongs in a job (app/jobs/), with
# # `never_retry Monk::Llm::BadRequest`: the other errors are worth
# # retrying. In development (fake://) the answer is the prompt.
# #   curl -X POST http://localhost:9292/translate -H "content-type: application/json" \
# #     -d '{"text": "Good morning", "to": "Italian"}'
# class App
#   post("/translate") do
#     text = params[:text].to_s
#     to = params[:to].to_s
#     halt 422, "no text, or too long" unless text.size.between?(1, 2_000)
#     halt 422, "not a language this app translates to" unless %w[English Italian French].include?(to)
#
#     reply = Monk::Llm.chat(system: "Translate the user's text to #{to}. Answer with the translation only.",
#       prompt: text, max_tokens: 1_000,)
#     json(translation: reply.text)
#   rescue Monk::Llm::Error
#     halt 502, "the translation service is unavailable"
#   end
# end
# monk:end
