# frozen_string_literal: true

triage = DSPyRb::Predict[TriageTicket].with_fields(
  urgent: { threshold: 0.8 },
  category: { instructions: "Which team's queue does the ticket belong in?" }
)
result = triage.call(subject: "Refund for order #1234", body: "I was charged twice for my coffee grinder.")

p result.to_h
