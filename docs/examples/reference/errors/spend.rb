# frozen_string_literal: true

lm = DSPyRb::DummyLM[[{ category: "billing" }]]
triage = DSPyRb::Predict[TriageTicket]

DSPyRb.context(lm:) do
  triage.call(subject: "Refund for order #1234", body: "I was charged twice for my coffee grinder.")
rescue DSPyRb::AdapterParseError => e
  p e.retryable
  p e.spend.calls.size
end
