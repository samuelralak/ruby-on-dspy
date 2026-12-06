# frozen_string_literal: true

# Labels a support ticket with a category and an urgent flag.
class TriageTicket < DSPyRb::Signature
  CATEGORIES = %w[billing shipping returns account bug other].freeze

  instructions "Triage a customer's support ticket for the support team."

  input :subject, String
  input :body, String

  output :category, DSPyRb::Types::Literal[*CATEGORIES]
  output :urgent, DSPyRb::Types::Boolean, desc: "Needs a reply today"
end
