# frozen_string_literal: true

demo = DSPyRb::Example[
  subject: "Refund for order #1234",
  body: "I was charged twice for my coffee grinder.",
  category: "billing",
  urgent: true
]
triage = DSPyRb::Predict[TriageTicket, demos: [demo]]

result = DSPyRb.context(lm: DSPyRb::DummyLM[[], follow_examples: true]) do
  triage.call(subject: "Refund for order #1234", body: "I was charged twice for my coffee grinder.")
end

p result.to_h
