# frozen_string_literal: true

lm = DSPyRb::DummyLM[[{ category: "billing", urgent: true }]]
triage = DSPyRb::Predict[TriageTicket]

result = DSPyRb.context(lm:) do
  triage.call(subject: "Refund for order #1234", body: "I was charged twice for my coffee grinder.")
end

call = result.spend.calls.first

p [call.model, call.usage.prompt_tokens, call.usage.completion_tokens, call.cost, call.cache_hit]
p call.cost_details
