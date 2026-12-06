# frozen_string_literal: true

details = DSPyRb::Predict[ExtractDetails].call(
  subject: "Refund for order #1234",
  body: "I was charged twice for my coffee grinder."
)

p details.to_h
