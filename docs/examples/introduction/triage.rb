# frozen_string_literal: true

require "ruby-on-dspy"

DSPyRb.configure do |config|
  config.lm = DSPyRb::LM["openai/gpt-6-luna", reasoning_effort: "none"]
end

# Labels a support ticket with a category and an urgent flag.
class TriageTicket < DSPyRb::Signature
  CATEGORIES = %w[billing shipping returns account bug other].freeze

  instructions "Triage a customer's support ticket for the support team."

  input :subject, String
  input :body, String

  output :category, DSPyRb::Types::Literal[*CATEGORIES]
  output :urgent, DSPyRb::Types::Boolean
end

triage = DSPyRb::Predict[TriageTicket]
result = triage.call(
  subject: "Export is broken",
  body: "The export button crashes the app."
)

puts result.category
puts result.urgent
