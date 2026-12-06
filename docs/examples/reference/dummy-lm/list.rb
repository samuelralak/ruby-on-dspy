# frozen_string_literal: true

lm = DSPyRb::DummyLM[[{ category: "billing", urgent: true }]]
triage = DSPyRb::Predict[TriageTicket]

result = DSPyRb.context(lm:) do
  triage.call(subject: "Refund for order #1234", body: "I was charged twice for my coffee grinder.")
end

p result.to_h
