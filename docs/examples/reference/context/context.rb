# frozen_string_literal: true

summarize = DSPyRb::Predict["ticket -> summary"]

result = DSPyRb.context(lm: DSPyRb::LM["openai/gpt-4.1-mini"]) do
  summarize.call(ticket: "Hi, I was charged twice for order 4521. Please refund one of the charges.")
end

puts result.summary
