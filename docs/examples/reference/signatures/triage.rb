# frozen_string_literal: true

triage = DSPyRb::Predict[TriageTicket]
result = triage.call(
  subject: "Refund for order #1234",
  body: "I was charged twice for my coffee grinder."
)

p result.to_h
