# frozen_string_literal: true

require "dspy-rb"

DSPyRb.configure do |config|
  config.lm = DSPyRb::LM["openai/gpt-4.1-mini"]
end

# Labels a support ticket with a category and an urgent flag.
class ClassifyTicket < DSPyRb::Signature
  input :ticket, String

  output :category, DSPyRb::Types::Literal["billing", "bug", "other"]
  output :urgent, DSPyRb::Types::Boolean
end

classify = DSPyRb::Predict[ClassifyTicket]
result = classify.call(ticket: "The export button crashes the app.")

puts result.category
puts result.urgent
