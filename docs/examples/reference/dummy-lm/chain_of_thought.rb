# frozen_string_literal: true

lm = DSPyRb::DummyLM[[{ plan: "A double charge is a billing issue.", category: "billing", urgent: true }]]
triage = DSPyRb::ChainOfThought[TriageTicket]

result = DSPyRb.context(lm:) do
  triage.call(subject: "Refund for order #1234", body: "I was charged twice for my coffee grinder.")
end

p result.to_h
