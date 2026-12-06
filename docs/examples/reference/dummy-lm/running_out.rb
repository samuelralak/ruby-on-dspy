# frozen_string_literal: true

lm = DSPyRb::DummyLM[[{ category: "billing", urgent: true }]]
triage = DSPyRb::Predict[TriageTicket]

DSPyRb.context(lm:) do
  2.times do
    p triage.call(subject: "Refund for order #1234", body: "I was charged twice for my coffee grinder.").to_h
  end
rescue DSPyRb::AdapterParseError => e
  p e.class
end

DSPyRb.context(lm: DSPyRb::DummyLM[[]]) do
  puts DSPyRb::Predict["question -> answer"].call(question: "What is the capital of France?").answer
end
