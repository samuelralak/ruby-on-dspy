# frozen_string_literal: true

require "dspy-rb"

DSPyRb.configure do |config|
  config.lm = DSPyRb::LM["openai/gpt-4.1-mini"]
end

# Sorts a support ticket by topic and urgency.
class ClassifyTicket < DSPyRb::Signature
  instructions "Classify the support ticket."

  input :ticket, String

  output :category, DSPyRb::Types::Literal["billing", "bug", "other"]
  output :urgent, DSPyRb::Types::Boolean, desc: "Needs a reply today"
end

classify = DSPyRb::Predict[ClassifyTicket]
result = classify.call(ticket: "The export button crashes the app.")

puts result.category
puts result.urgent
