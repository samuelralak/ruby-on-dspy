# frozen_string_literal: true

require "dspy-rb"

DSPyRb.configure do |config|
  config.lm = DSPyRb::LM["openai/gpt-4.1-mini"]
  config.env = { "OPENAI_API_KEY" => ENV.fetch("OPENAI_API_KEY") }
end

# Sorts a support ticket by topic and urgency.
class TriageTicket < DSPyRb::Signature
  instructions "Classify the support ticket."

  input :ticket, String

  output :category, DSPyRb::Types::Literal["billing", "bug", "other"]
  output :urgent, DSPyRb::Types::Boolean, desc: "Needs a reply today"
end

triage = DSPyRb::Predict[TriageTicket]
result = triage.call(ticket: "The export button crashes the app.")

puts result.category
puts result.urgent
