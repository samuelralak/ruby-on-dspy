# frozen_string_literal: true

triage = DSPyRb::ChainOfThought[TriageTicket, reasoning: :written]
result = triage.call(
  subject: "Refund for order #1234",
  body: "I was charged twice for my coffee grinder."
)

p result.to_h
