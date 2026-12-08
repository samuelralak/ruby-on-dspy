# frozen_string_literal: true

sol = DSPyRb::LM["openai/gpt-6-sol", reasoning_effort: "none"]

summarize = DSPyRb::Predict["ticket -> summary"]
reply = DSPyRb::Predict["ticket -> reply", lm: sol]

ticket = "Hi, I was charged twice for order 4521. Please refund one of the charges."

puts summarize.call(ticket:).spend.calls.first.model
puts reply.call(ticket:).spend.calls.first.model
